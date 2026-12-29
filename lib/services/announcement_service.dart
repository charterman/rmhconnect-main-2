import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:rmhconnect/services/live_events.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/services/session.dart';

/// One branch's copy of an announcement
/// (`organizations/{orgId}/announcements/{id}`).
///
/// Fields: `description`, `timestamp`, `postedBy`, `postedByUid`,
/// `postGroupId` (shared by the copies of a post sent to several branches),
/// `pinned` / `pinnedBy` / `pinnedByName` / `pinnedAt` (pinned for everyone
/// by an admin), `readBy` (uids of members who have seen it), `editedAt`.
class Announcement {
  final String orgId;
  final String id;
  final String orgName;
  final Map<String, dynamic> data;
  const Announcement(this.orgId, this.id, this.orgName, this.data);

  factory Announcement.fromFeedMap(Map<String, dynamic> m) => Announcement(
        (m['orgId'] ?? '').toString(),
        (m['id'] ?? '').toString(),
        (m['orgName'] ?? '').toString(),
        m,
      );

  String get path => AnnouncementService.pathOf(orgId, id);
  DocumentReference<Map<String, dynamic>> get ref => Session.db.doc(path);

  String get description => (data['description'] ?? '').toString();
  String get postedBy => (data['postedBy'] ?? 'Unknown').toString();
  DateTime? get timestamp => (data['timestamp'] as Timestamp?)?.toDate();
  DateTime? get editedAt => (data['editedAt'] as Timestamp?)?.toDate();
  bool get pinned => data['pinned'] == true;
  String get pinnedByName => (data['pinnedByName'] ?? '').toString();
  DateTime? get pinnedAt => (data['pinnedAt'] as Timestamp?)?.toDate();
  List<String> get readBy => List<String>.from(data['readBy'] ?? const []);
  bool isReadBy(String uid) => readBy.contains(uid);

  /// Copies of one post (same group and same text) are shown as one card.
  String get groupKey {
    final g = data['postGroupId'];
    return g is String && g.isNotEmpty ? '$g|$description' : path;
  }
}

/// One card in a volunteer's feed: an announcement, possibly posted to
/// several of their branches.
class FeedItem {
  final List<Announcement> copies;
  final bool pinnedByMe;

  /// The signed-in user has seen this (recorded on their own profile, or in
  /// the announcement's `readBy`).
  final bool seenByMe;
  const FeedItem(this.copies, this.pinnedByMe, {this.seenByMe = false});

  Announcement get main => copies.first;
  List<String> get paths => [for (final c in copies) c.path];
  String get orgNames => copies.map((c) => c.orgName).toSet().join(', ');
  bool get pinnedForEveryone => copies.any((c) => c.pinned);
  bool get isPinned => pinnedForEveryone || pinnedByMe;
  bool isReadBy(String uid) => seenByMe || copies.any((c) => c.isReadBy(uid));
}

/// Pinning, read tracking and editing for branch announcements.
class AnnouncementService {
  AnnouncementService._();

  /// How far back the feed goes; pinned announcements always show.
  static const recentDays = 30;

  /// Field on `users/{uid}`: paths of announcements the user pinned for
  /// themselves.
  static const personalPinsField = 'pinnedAnnouncements';

  /// Field on `users/{uid}`: paths of announcements the user has seen. Kept
  /// on the user's own profile so their unread count always clears, even if
  /// the announcement itself can't be updated.
  static const seenField = 'seenAnnouncements';

  static String pathOf(String orgId, String id) =>
      'organizations/$orgId/announcements/$id';

  static String? get _uid => Session.auth.currentUser?.uid;

  // ── Volunteer feed ────────────────────────────────────────────────────────

  /// Live feed for the signed-in volunteer: the last [recentDays] days from
  /// their branches, plus anything pinned (by an admin, or by them) however
  /// old. Pinned cards come first, then newest first.
  static Stream<List<FeedItem>> watchFeed() {
    final now = DateTime.now();
    final since = Timestamp.fromDate(DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: recentDays)));

    // Recent ones from the volunteer's charities, plus every announcement
    // their organizations chose to share with them.
    final recent = combineLatest2(
      watchJoinedBranchCollection(
        collection: 'announcements',
        query: (q) => q
            .where('timestamp', isGreaterThanOrEqualTo: since)
            .orderBy('timestamp'),
        sortField: 'timestamp',
        newestFirst: true,
      ),
      PartnerOrgService.watchShared('announcements'),
      (List<Map<String, dynamic>> own, List<Map<String, dynamic>> shared) =>
          mergeWithShared(own, shared, 'timestamp', newestFirst: true),
    );
    final pinned = watchJoinedBranchCollection(
      collection: 'announcements',
      query: (q) => q.where('pinned', isEqualTo: true),
      sortField: 'timestamp',
      newestFirst: true,
    );

    return _combine3(recent, pinned, _watchPersonalPins(),
        (List<Map<String, dynamic>> r, List<Map<String, dynamic>> p,
            _PersonalPins mine) {
      final byPath = <String, Announcement>{};
      for (final m in [...r, ...p]) {
        final a = Announcement.fromFeedMap(m);
        byPath[a.path] = a;
      }
      for (final a in mine.docs) {
        // Only from branches the volunteer still belongs to.
        if (mine.joined.contains(a.orgName)) byPath.putIfAbsent(a.path, () => a);
      }

      final groups = <String, List<Announcement>>{};
      for (final a in byPath.values) {
        groups.putIfAbsent(a.groupKey, () => []).add(a);
      }
      final uid = _uid;
      final items = [
        for (final copies in groups.values)
          FeedItem(
            copies,
            copies.any((c) => mine.paths.contains(c.path)),
            seenByMe: copies.any((c) =>
                mine.seen.contains(c.path) || (uid != null && c.isReadBy(uid))),
          ),
      ];
      int newest(FeedItem i) => i.main.timestamp?.millisecondsSinceEpoch ?? 0;
      items.sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        return newest(b).compareTo(newest(a));
      });
      return items;
    });
  }

  /// Records that the signed-in user has seen every copy in [paths]: on
  /// their own profile (clears their unread count and "New" marker) and in
  /// each announcement's `readBy` (for the admins' "Seen by" count).
  static Future<void> markRead(Iterable<String> paths) async {
    final uid = _uid;
    final list = paths.toList();
    if (uid == null || list.isEmpty) return;
    final db = Session.db;
    // Separate writes, so one being refused doesn't stop the other.
    final mine = db.collection('users').doc(uid).update({
      seenField: FieldValue.arrayUnion(list),
    });
    final counts = () {
      final batch = db.batch();
      for (final p in list) {
        batch.update(db.doc(p), {'readBy': FieldValue.arrayUnion([uid])});
      }
      return batch.commit();
    }();
    for (final f in [mine, counts]) {
      try {
        await f;
      } catch (_) {
        // Best effort; never block reading.
      }
    }
  }

  /// Pins or unpins an announcement just for the signed-in user.
  static Future<void> setPinnedForMe(FeedItem item, bool pin) async {
    final uid = _uid;
    if (uid == null) return;
    await Session.db.collection('users').doc(uid).update({
      personalPinsField: pin
          ? FieldValue.arrayUnion([item.main.path])
          : FieldValue.arrayRemove(item.paths),
    });
  }

  // ── Admin actions ─────────────────────────────────────────────────────────

  /// Pins or unpins an announcement for everyone in its branch.
  static Future<void> setPinnedForEveryone(Announcement a, bool pin) async {
    final uid = _uid;
    String name = '';
    if (pin && uid != null) {
      final me = await Session.db.collection('users').doc(uid).get();
      name = (me.data()?['name'] ?? '').toString();
    }
    await a.ref.update(pin
        ? {
            'pinned': true,
            'pinnedBy': uid,
            'pinnedByName': name,
            'pinnedAt': FieldValue.serverTimestamp(),
          }
        : {
            'pinned': false,
            'pinnedBy': FieldValue.delete(),
            'pinnedByName': FieldValue.delete(),
            'pinnedAt': FieldValue.delete(),
          });
  }

  static Future<void> edit(Announcement a, String text) => a.ref.update({
        'description': text.trim(),
        'editedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> delete(Announcement a) => a.ref.delete();

  /// Live list of one branch's announcements: pinned first, then newest.
  static Stream<List<Announcement>> watchBranch(String orgId, String orgName) =>
      Session.db
          .collection('organizations')
          .doc(orgId)
          .collection('announcements')
          .orderBy('timestamp', descending: true)
          .snapshots()
          .map((snap) {
        final list = [
          for (final d in snap.docs) Announcement(orgId, d.id, orgName, d.data())
        ];
        // Stable: keeps newest-first order inside each group.
        return [...list.where((a) => a.pinned), ...list.where((a) => !a.pinned)];
      });

  /// The branch's members who can read announcements (people with a login;
  /// offline profiles can't), for "Seen by X of Y".
  static Future<List<({String uid, String name})>> membersOf(
      String orgName) async {
    final snap = await Session.db
        .collection('users')
        .where('orgs', arrayContains: orgName)
        .get();
    return [
      for (final d in snap.docs)
        if (d.data()['isDummy'] != true)
          (uid: d.id, name: (d.data()['name'] ?? 'Unnamed').toString()),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// The user's personal pins, kept live: their paths, the announcement
  /// documents, and the branches the user has joined.
  static Stream<_PersonalPins> _watchPersonalPins() {
    final uid = _uid;
    if (uid == null) return Stream.value(const _PersonalPins(<String>[], <String>[], <String>{}, <Announcement>[]));
    final db = Session.db;

    late StreamController<_PersonalPins> controller;
    StreamSubscription? userSub;
    final docSubs = <String, StreamSubscription>{};
    final docs = <String, Announcement?>{};
    var paths = <String>[];
    var joined = <String>[];
    var seen = <String>{};

    void emit() {
      if (!paths.every(docs.containsKey)) return; // still loading
      controller.add(_PersonalPins(paths, joined, seen,
          [for (final p in paths) docs[p]].whereType<Announcement>().toList()));
    }

    controller = StreamController<_PersonalPins>(
      onListen: () {
        userSub = db.collection('users').doc(uid).snapshots().listen((snap) {
          final data = snap.data() ?? {};
          joined = List<String>.from(data['orgs'] ?? const []);
          seen = Set<String>.from(data[seenField] ?? const []);
          final next = List<String>.from(data[personalPinsField] ?? const []);
          for (final p in paths.where((p) => !next.contains(p))) {
            docSubs.remove(p)?.cancel();
            docs.remove(p);
          }
          paths = next;
          for (final p in next.where((p) => !docSubs.containsKey(p))) {
            final parts = p.split('/'); // organizations/{orgId}/announcements/{id}
            if (parts.length != 4) {
              docs[p] = null;
              continue;
            }
            docSubs[p] = db.doc(p).snapshots().listen((d) async {
              final data = d.data();
              if (data == null) {
                docs[p] = null; // deleted
              } else {
                final branch = await OrgDirectory.byId(parts[1]);
                docs[p] = Announcement(parts[1], parts[3], branch?.name ?? '', {
                  'id': parts[3],
                  'orgId': parts[1],
                  ...data,
                });
              }
              emit();
            }, onError: (_) {
              docs[p] = null;
              emit();
            });
          }
          emit();
        }, onError: controller.addError);
      },
      onCancel: () async {
        await userSub?.cancel();
        for (final s in docSubs.values) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }

  /// Emits [combine] of the latest value of each stream once all three have
  /// emitted, and again whenever any of them does.
  static Stream<R> _combine3<A, B, C, R>(Stream<A> a, Stream<B> b, Stream<C> c,
      R Function(A, B, C) combine) {
    late StreamController<R> controller;
    final subs = <StreamSubscription>[];
    A? va;
    B? vb;
    C? vc;
    var ha = false, hb = false, hc = false;
    void emit() {
      if (ha && hb && hc) controller.add(combine(va as A, vb as B, vc as C));
    }

    controller = StreamController<R>(
      onListen: () {
        subs.add(a.listen((v) {
          va = v;
          ha = true;
          emit();
        }, onError: controller.addError));
        subs.add(b.listen((v) {
          vb = v;
          hb = true;
          emit();
        }, onError: controller.addError));
        subs.add(c.listen((v) {
          vc = v;
          hc = true;
          emit();
        }, onError: controller.addError));
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}

/// The signed-in volunteer's feed, kept live while it exists. One instance
/// can drive both the Announcements tab's unread count and the list.
class AnnouncementFeed extends ChangeNotifier {
  AnnouncementFeed() {
    _sub = AnnouncementService.watchFeed().listen((v) {
      items = v;
      loaded = true;
      error = null;
      notifyListeners();
    }, onError: (Object e) {
      error = e;
      loaded = true;
      notifyListeners();
    });
  }

  StreamSubscription<List<FeedItem>>? _sub;
  List<FeedItem> items = const [];
  bool loaded = false;
  Object? error;

  /// Announcements the user hasn't seen yet.
  int unreadCount(String? uid) =>
      uid == null ? 0 : items.where((i) => !i.isReadBy(uid)).length;

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

class _PersonalPins {
  final List<String> paths;
  final List<String> joined;
  final Set<String> seen;
  final List<Announcement> docs;
  const _PersonalPins(this.paths, this.joined, this.seen, this.docs);
}
