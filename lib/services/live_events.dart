import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/partner_org_service.dart';

/// Live list of events in the branches the signed-in volunteer has joined
/// (`users/{uid}.orgs`). Emits again whenever the joined branches, a branch,
/// or any of its events change, so hosts, times and new events show at once.
///
/// Each event map has the event's fields plus `id`, `orgId`, `orgName`,
/// `orgLocation` and `orgUrl`, sorted by `dateTime`.
Stream<List<Map<String, dynamic>>> watchJoinedBranchEvents(
    {bool upcomingOnly = true}) {
  final since = Timestamp.fromDate(DateTime.now());
  return watchJoinedBranchCollection(
    collection: 'activities',
    query: (q) => (upcomingOnly
            ? q.where('dateTime', isGreaterThanOrEqualTo: since)
            : q)
        .orderBy('dateTime'),
    sortField: 'dateTime',
  );
}

/// Like [watchJoinedBranchEvents] but for any per-branch subcollection
/// (e.g. 'announcements'). [query] narrows / orders each branch's
/// collection; results from all branches are sorted by [sortField]
/// ([newestFirst] for announcements).
Stream<List<Map<String, dynamic>>> watchJoinedBranchCollection({
  required String collection,
  required Query<Map<String, dynamic>> Function(
          Query<Map<String, dynamic>> q)
      query,
  required String sortField,
  bool newestFirst = false,
}) {
  final db = Session.db;
  final uid = Session.auth.currentUser?.uid;
  if (uid == null) return Stream.error(Exception('User not logged in'));

  late StreamController<List<Map<String, dynamic>>> controller;
  StreamSubscription? userSub;
  final orgSubs = <String, StreamSubscription>{}; // by org name
  final activitySubs = <String, StreamSubscription>{}; // by org name
  final eventsByOrg = <String, List<Map<String, dynamic>>>{};
  var joined = <String>[];

  void emit() {
    if (!joined.every(eventsByOrg.containsKey)) return; // still loading
    final all = [for (final org in joined) ...?eventsByOrg[org]]
      ..sort((a, b) {
        final at = (a[sortField] as Timestamp?)?.toDate() ?? DateTime.now();
        final bt = (b[sortField] as Timestamp?)?.toDate() ?? DateTime.now();
        return newestFirst ? bt.compareTo(at) : at.compareTo(bt);
      });
    controller.add(all);
  }

  void watchOrg(String orgName) {
    orgSubs[orgName] = OrgDirectory.watchByName(orgName).listen((orgDoc) {
      activitySubs.remove(orgName)?.cancel();
      if (orgDoc == null) {
        eventsByOrg[orgName] = [];
        emit();
        return;
      }
      final orgData = orgDoc.data;
      final q = query(db
          .collection('organizations')
          .doc(orgDoc.id)
          .collection(collection));
      activitySubs[orgName] = q.snapshots().listen((snap) {
        eventsByOrg[orgName] = snap.docs
            .map((doc) => {
                  'id': doc.id,
                  'orgId': orgDoc.id,
                  'orgName': orgData['name'] ?? orgName,
                  'orgLocation': orgData['location'],
                  'orgUrl': orgData['url'],
                  ...doc.data(),
                })
            .toList();
        emit();
      }, onError: controller.addError);
    }, onError: controller.addError);
  }

  controller = StreamController<List<Map<String, dynamic>>>(
    onListen: () {
      userSub = db.collection('users').doc(uid).snapshots().listen((snap) {
        final next = List<String>.from(snap.data()?['orgs'] ?? []);
        for (final org in joined.where((o) => !next.contains(o))) {
          orgSubs.remove(org)?.cancel();
          activitySubs.remove(org)?.cancel();
          eventsByOrg.remove(org);
        }
        joined = next;
        for (final org in next.where((o) => !orgSubs.containsKey(o))) {
          watchOrg(org);
        }
        emit();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await userSub?.cancel();
      for (final s in [...orgSubs.values, ...activitySubs.values]) {
        await s.cancel();
      }
    },
  );
  return controller.stream;
}

/// Live list of the events in one branch that the signed-in user has a spot
/// in (`participants/{uid}` exists). [past] picks events that have started
/// (true) or upcoming ones (false). Updates when events change or when the
/// user is approved / removed.
Stream<List<Map<String, dynamic>>> watchMyEventsInBranch(String orgId,
    {required bool past}) {
  final db = Session.db;
  final uid = Session.auth.currentUser?.uid;
  if (uid == null) return Stream.value(const []);

  late StreamController<List<Map<String, dynamic>>> controller;
  StreamSubscription? eventsSub;
  final joinSubs = <String, StreamSubscription>{}; // by event id
  final joined = <String, bool>{}; // event id -> has a spot
  var events = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
  final now = Timestamp.now();

  void emit() {
    if (!events.every((e) => joined.containsKey(e.id))) return; // loading
    controller.add([
      for (final e in events)
        if (joined[e.id] == true)
          {'id': e.id, 'orgID': orgId, 'orgId': orgId, ...e.data()},
    ]);
  }

  controller = StreamController<List<Map<String, dynamic>>>(
    onListen: () {
      final activities =
          db.collection('organizations').doc(orgId).collection('activities');
      final q = past
          ? activities.where('dateTime', isLessThanOrEqualTo: now)
          : activities.where('dateTime', isGreaterThan: now);
      eventsSub = q.orderBy('dateTime').snapshots().listen((snap) {
        events = snap.docs;
        final ids = events.map((e) => e.id).toSet();
        for (final id in joinSubs.keys.toList()) {
          if (!ids.contains(id)) {
            joinSubs.remove(id)?.cancel();
            joined.remove(id);
          }
        }
        for (final e in events.where((e) => !joinSubs.containsKey(e.id))) {
          joinSubs[e.id] = activities
              .doc(e.id)
              .collection('participants')
              .doc(uid)
              .snapshots()
              .listen((p) {
            joined[e.id] = p.exists;
            emit();
          }, onError: (_) {
            joined[e.id] = false;
            emit();
          });
        }
        emit();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await eventsSub?.cancel();
      for (final s in joinSubs.values) {
        await s.cancel();
      }
    },
  );
  return controller.stream;
}

/// Emits [combine] of the latest values of [a] and [b] once both have
/// emitted, and again whenever either does.
Stream<R> combineLatest2<A, B, R>(
    Stream<A> a, Stream<B> b, R Function(A a, B b) combine) {
  late StreamController<R> controller;
  StreamSubscription<A>? sa;
  StreamSubscription<B>? sb;
  A? va;
  B? vb;
  var ha = false, hb = false;
  void emit() {
    if (ha && hb) controller.add(combine(va as A, vb as B));
  }

  controller = StreamController<R>(
    onListen: () {
      sa = a.listen((v) {
        va = v;
        ha = true;
        emit();
      }, onError: controller.addError);
      sb = b.listen((v) {
        vb = v;
        hb = true;
        emit();
      }, onError: controller.addError);
    },
    onCancel: () async {
      await sa?.cancel();
      await sb?.cancel();
    },
  );
  return controller.stream;
}

/// Items from the volunteer's own charities plus those their organizations
/// shared with them, without duplicates (their own charity's copy wins).
List<Map<String, dynamic>> mergeWithShared(List<Map<String, dynamic>> own,
    List<Map<String, dynamic>> shared, String sortField,
    {bool newestFirst = false}) {
  final seen = {for (final e in own) '${e['orgId']}/${e['id']}'};
  final all = [
    ...own,
    for (final e in shared)
      if (seen.add('${e['orgId']}/${e['id']}')) e,
  ];
  all.sort((x, y) {
    final xt = (x[sortField] as Timestamp?)?.toDate() ?? DateTime.now();
    final yt = (y[sortField] as Timestamp?)?.toDate() ?? DateTime.now();
    return newestFirst ? yt.compareTo(xt) : xt.compareTo(yt);
  });
  return all;
}

/// Upcoming events for the signed-in volunteer: from the charities they've
/// been approved to join, plus events their organizations shared with them.
Stream<List<Map<String, dynamic>>> watchMyEvents() {
  final now = DateTime.now();
  return combineLatest2(
    watchJoinedBranchEvents(),
    PartnerOrgService.watchShared('activities').map((items) => [
          for (final e in items)
            if (((e['dateTime'] as Timestamp?)?.toDate() ?? now).isAfter(now)) e,
        ]),
    (List<Map<String, dynamic>> own, List<Map<String, dynamic>> shared) =>
        mergeWithShared(own, shared, 'dateTime'),
  );
}

/// One subscription to [source] shared by any number of listeners; each new
/// listener gets the latest value straight away (so a tab opened later
/// doesn't wait for the next change). The source is cancelled when the last
/// listener goes.
Stream<T> shareReplay<T>(Stream<T> source) {
  T? last;
  var has = false;
  StreamSubscription<T>? sub;
  final listeners = <MultiStreamController<T>>{};
  return Stream<T>.multi((c) {
    if (has) c.add(last as T);
    listeners.add(c);
    sub ??= source.listen((v) {
      last = v;
      has = true;
      for (final l in [...listeners]) {
        l.add(v);
      }
    }, onError: (Object e, StackTrace s) {
      for (final l in [...listeners]) {
        l.addError(e, s);
      }
    });
    c.onCancel = () {
      listeners.remove(c);
      if (listeners.isEmpty) {
        sub?.cancel();
        sub = null;
        has = false;
      }
    };
  });
}
