import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';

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
    orgSubs[orgName] = db
        .collection('organizations')
        .where('name', isEqualTo: orgName)
        .limit(1)
        .snapshots()
        .listen((orgSnap) {
      activitySubs.remove(orgName)?.cancel();
      if (orgSnap.docs.isEmpty) {
        eventsByOrg[orgName] = [];
        emit();
        return;
      }
      final orgDoc = orgSnap.docs.first;
      final orgData = orgDoc.data();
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
