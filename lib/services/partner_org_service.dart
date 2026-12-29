import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/session.dart';

/// An organization (a school, company, club, faith group…) whose people
/// volunteer together. Called a "partner organization" in code so it isn't
/// confused with charities (the `organizations` collection) or group events.
///
/// Data:
/// - `partnerOrgs/{orgId}`: `name`, `description`, `leaders` (uids),
///   `createdBy`, `createdAt`, `contactEmail`, `contactPhone`, and `status`:
///   a new organization is pending until any admin approves it. Until then
///   it can't take members or follow charities, and only its creator (and
///   admins) see it.
/// - `partnerOrgMembers/{orgId}_{uid}`: a request to join or a membership:
///   `status`, `fullName`, `email`, `phone`, `photoUrl`, `role`
///   ('leader' / 'member'). Approved members also have the org's id in
///   `users/{uid}.partnerOrgs`.
/// - `partnerFollows/{orgId}_{branchId}`: the organization's request to
///   follow a charity, approved by the charity's admins.
/// - `sharedWithOrgs` (org ids) on a charity's events and announcements:
///   what the organization's leaders chose to show their members.
class PartnerOrg {
  final String id;
  final Map<String, dynamic> data;
  const PartnerOrg(this.id, this.data);

  String get name => (data['name'] ?? 'Organization').toString();
  String get description => (data['description'] ?? '').toString();
  List<String> get leaders => List<String>.from(data['leaders'] ?? const []);
  bool isLeader(String? uid) => uid != null && leaders.contains(uid);

  /// pending / approved / denied, decided by an admin.
  String get status => (data['status'] ?? ApplicationStatus.pending).toString();
  bool get approved => status == ApplicationStatus.approved;
  String get decisionNote => (data['decisionNote'] ?? '').toString();
}

class PartnerOrgService {
  PartnerOrgService._();

  static FirebaseFirestore get _db => Session.db;
  static String? get _uid => Session.auth.currentUser?.uid;

  static CollectionReference<Map<String, dynamic>> get orgs => _db.collection('partnerOrgs');
  static CollectionReference<Map<String, dynamic>> get members =>
      _db.collection('partnerOrgMembers');
  static CollectionReference<Map<String, dynamic>> get follows =>
      _db.collection('partnerFollows');

  static String memberId(String orgId, String uid) => '${orgId}_$uid';
  static String followId(String orgId, String branchId) => '${orgId}_$branchId';

  static const userField = 'partnerOrgs';

  /// Written with every change a leader makes to someone's [userField] (and
  /// to a shared item's `sharedWithOrgs`), naming the organization, so the
  /// Firestore rules can check the change was made by one of its leaders.
  static const changedByOrgField = 'partnerOrgsChangedBy';
  static const sharedByField = 'sharedChangedBy';

  static Future<String> _myName() async {
    final uid = _uid;
    if (uid == null) return '';
    final me = await _db.collection('users').doc(uid).get();
    return (me.data()?['name'] ?? '').toString();
  }

  // ── Organizations ─────────────────────────────────────────────────────────

  static Stream<List<PartnerOrg>> watchAll() => orgs.snapshots().map((s) =>
      [for (final d in s.docs) PartnerOrg(d.id, d.data())]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));

  static Stream<PartnerOrg?> watch(String orgId) => orgs.doc(orgId).snapshots().map(
      (s) => s.data() == null ? null : PartnerOrg(s.id, s.data()!));

  /// Throws if another organization (that wasn't declined) has this name.
  static Future<void> _checkName(String name, {String? except}) async {
    final existing = await orgs.get();
    if (existing.docs.any((d) =>
        d.id != except &&
        d.data()['status'] != ApplicationStatus.denied &&
        (d.data()['name'] ?? '').toString().trim().toLowerCase() ==
            name.toLowerCase())) {
      throw StateError('An organization called "$name" already exists.');
    }
  }

  /// Asks for a new organization. The creator verifies themselves the same
  /// way members do, and becomes its first leader once an admin approves.
  static Future<String> create({
    required String name,
    required String description,
    required String fullName,
    required String email,
    required String phone,
    required File photo,
  }) async {
    final uid = _uid;
    if (uid == null) throw StateError('Not signed in');
    final clean = name.trim();
    await _checkName(clean);
    final ref = orgs.doc();
    final photoId = await MembershipService.savePhoto(photo, 'org_${ref.id}', orgId: ref.id);
    final batch = _db.batch();
    batch.set(ref, {
      'name': clean,
      'description': description.trim(),
      'leaders': [uid],
      'createdBy': uid,
      'createdAt': FieldValue.serverTimestamp(),
      'contactEmail': email.trim(),
      'contactPhone': phone.trim(),
      'status': ApplicationStatus.pending,
      'submittedAt': FieldValue.serverTimestamp(),
    });
    batch.set(members.doc(memberId(ref.id, uid)), {
      'orgId': ref.id,
      'orgName': clean,
      'uid': uid,
      'status': ApplicationStatus.pending,
      'role': 'leader',
      'fullName': fullName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'photoId': photoId,
      'submittedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return ref.id;
  }

  /// Sends a declined organization to the admins again.
  static Future<void> resubmit(
      PartnerOrg org, String name, String description) async {
    final uid = _uid;
    if (uid == null) throw StateError('Not signed in');
    final clean = name.trim();
    await _checkName(clean, except: org.id);
    final batch = _db.batch();
    batch.update(orgs.doc(org.id), {
      'name': clean,
      'description': description.trim(),
      'status': ApplicationStatus.pending,
      'submittedAt': FieldValue.serverTimestamp(),
      'decisionNote': '',
    });
    batch.update(members.doc(memberId(org.id, uid)), {
      'orgName': clean,
      'status': ApplicationStatus.pending,
      'submittedAt': FieldValue.serverTimestamp(),
      'decisionNote': '',
    });
    await batch.commit();
  }

  /// Withdraws an organization that hasn't been approved.
  static Future<void> withdraw(PartnerOrg org) async {
    final batch = _db.batch();
    batch.delete(orgs.doc(org.id));
    batch.delete(members.doc(memberId(org.id, _uid!)));
    await batch.commit();
  }

  // ── Approving new organizations (any admin) ───────────────────────────────

  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPendingOrgs() =>
      orgs.where('status', isEqualTo: ApplicationStatus.pending).snapshots();

  /// The creator's details and photo, for the admin deciding.
  static Future<Map<String, dynamic>> creatorOf(PartnerOrg org) async =>
      (await members
              .doc(memberId(org.id, (org.data['createdBy'] ?? '').toString()))
              .get())
          .data() ??
      {};

  static Future<void> _decide(String orgId, String status, String note) async {
    final org = (await orgs.doc(orgId).get()).data();
    if (org == null) throw StateError('This organization no longer exists.');
    if (org['status'] != ApplicationStatus.pending) {
      throw StateError('Another admin has already decided on this one.');
    }
    final creator = org['createdBy'] as String;
    final decision = {
      'status': status,
      'decidedBy': _uid,
      'decidedByName': await _myName(),
      'decidedAt': FieldValue.serverTimestamp(),
      'decisionNote': note.trim(),
    };
    final batch = _db.batch();
    batch.update(orgs.doc(orgId), decision);
    batch.update(members.doc(memberId(orgId, creator)), decision);
    if (status == ApplicationStatus.approved) {
      batch.update(_db.collection('users').doc(creator), {
        userField: FieldValue.arrayUnion([orgId]),
        changedByOrgField: orgId,
      });
    }
    await batch.commit();
  }

  static Future<void> approveOrg(String orgId) =>
      _decide(orgId, ApplicationStatus.approved, '');
  static Future<void> declineOrg(String orgId, String note) =>
      _decide(orgId, ApplicationStatus.denied, note);

  // ── Members ───────────────────────────────────────────────────────────────

  /// The signed-in user's request or membership in [orgId], live.
  static Stream<Map<String, dynamic>?> watchMine(String orgId) {
    final uid = _uid;
    if (uid == null) return Stream.value(null);
    return members.doc(memberId(orgId, uid)).snapshots().map((s) => s.data());
  }

  /// Organizations the signed-in user belongs to or has asked to join.
  static Stream<List<Map<String, dynamic>>> watchMyMemberships() {
    final uid = _uid;
    if (uid == null) return Stream.value(const []);
    return members
        .where('uid', isEqualTo: uid)
        .snapshots()
        .map((s) => [for (final d in s.docs) d.data()]);
  }

  /// Asks to join [org] with a live photo, full name and a phone or email.
  static Future<void> requestToJoin({
    required PartnerOrg org,
    required String fullName,
    required String email,
    required String phone,
    required File photo,
  }) async {
    final uid = _uid;
    if (uid == null) throw StateError('Not signed in');
    final photoId = await MembershipService.savePhoto(photo, 'org_${org.id}', orgId: org.id);
    await members.doc(memberId(org.id, uid)).set({
      'orgId': org.id,
      'orgName': org.name,
      'uid': uid,
      'status': ApplicationStatus.pending,
      'role': 'member',
      'fullName': fullName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'photoId': photoId,
      'submittedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Everyone who has asked to join [orgId] or belongs to it, live.
  static Stream<List<Map<String, dynamic>>> watchMembers(String orgId) => members
      .where('orgId', isEqualTo: orgId)
      .snapshots()
      .map((s) => [for (final d in s.docs) {'docId': d.id, ...d.data()}]
        ..sort((a, b) => (a['fullName'] ?? '')
            .toString()
            .toLowerCase()
            .compareTo((b['fullName'] ?? '').toString().toLowerCase())));

  static Future<void> approveMember(String memberDocId) async {
    final snap = await members.doc(memberDocId).get();
    final m = snap.data();
    if (m == null) throw StateError('This request no longer exists.');
    final batch = _db.batch();
    batch.update(_db.collection('users').doc(m['uid'] as String), {
      userField: FieldValue.arrayUnion([m['orgId']]),
      // Lets the security rules check the leader may change this.
      changedByOrgField: m['orgId'],
    });
    batch.update(snap.reference, {
      'status': ApplicationStatus.approved,
      'decidedBy': _uid,
      'decidedByName': await _myName(),
      'decidedAt': FieldValue.serverTimestamp(),
      'decisionNote': '',
    });
    await batch.commit();
  }

  static Future<void> declineMember(String memberDocId, String note) async =>
      members.doc(memberDocId).update({
        'status': ApplicationStatus.denied,
        'decidedBy': _uid,
        'decidedByName': await _myName(),
        'decidedAt': FieldValue.serverTimestamp(),
        'decisionNote': note.trim(),
      });

  /// Removes someone from the organization (or the user leaving it).
  static Future<void> removeMember(String orgId, String uid) async {
    final org = await orgs.doc(orgId).get();
    final leaders = List<String>.from(org.data()?['leaders'] ?? const []);
    if (leaders.contains(uid) && leaders.length == 1) {
      throw StateError('Make someone else a leader first. An organization needs at least one leader.');
    }
    final batch = _db.batch();
    batch.update(_db.collection('users').doc(uid), {
      userField: FieldValue.arrayRemove([orgId]),
      changedByOrgField: orgId,
    });
    batch.delete(members.doc(memberId(orgId, uid)));
    if (leaders.contains(uid)) {
      batch.update(orgs.doc(orgId), {'leaders': FieldValue.arrayRemove([uid])});
    }
    await batch.commit();
  }

  /// Makes a member a leader, or back to a member.
  static Future<void> setLeader(String orgId, String uid, bool leader) async {
    if (!leader) {
      final org = await orgs.doc(orgId).get();
      final leaders = List<String>.from(org.data()?['leaders'] ?? const []);
      if (leaders.length <= 1) {
        throw StateError('An organization needs at least one leader.');
      }
    }
    final batch = _db.batch();
    batch.update(orgs.doc(orgId), {
      'leaders': leader ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
    });
    batch.update(members.doc(memberId(orgId, uid)), {'role': leader ? 'leader' : 'member'});
    await batch.commit();
  }

  // ── Following charities ───────────────────────────────────────────────────

  /// Asks a charity's admins to let [org] follow it.
  static Future<void> requestFollow(PartnerOrg org, Branch branch, String note) async {
    final memberCount = (await members
            .where('orgId', isEqualTo: org.id)
            .where('status', isEqualTo: ApplicationStatus.approved)
            .count()
            .get())
        .count;
    await follows.doc(followId(org.id, branch.id)).set({
      'orgId': org.id,
      'orgName': org.name,
      'orgDescription': org.description,
      'branchId': branch.id,
      'branchName': branch.name,
      'status': ApplicationStatus.pending,
      'note': note.trim(),
      'memberCount': memberCount ?? 0,
      'requestedBy': _uid,
      'requestedByName': await _myName(),
      'requestedAt': FieldValue.serverTimestamp(),
    });
  }

  /// The charities [orgId] follows or has asked to follow, live.
  static Stream<List<Map<String, dynamic>>> watchFollowsOf(String orgId) => follows
      .where('orgId', isEqualTo: orgId)
      .snapshots()
      .map((s) => [for (final d in s.docs) {'docId': d.id, ...d.data()}]);

  /// Pending follow requests, live (callers keep only their own charities).
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPendingFollows() =>
      follows.where('status', isEqualTo: ApplicationStatus.pending).snapshots();

  static Future<void> approveFollow(String followDocId) async =>
      follows.doc(followDocId).update({
        'status': ApplicationStatus.approved,
        'decidedBy': _uid,
        'decidedByName': await _myName(),
        'decidedAt': FieldValue.serverTimestamp(),
        'decisionNote': '',
      });

  static Future<void> declineFollow(String followDocId, String note) async =>
      follows.doc(followDocId).update({
        'status': ApplicationStatus.denied,
        'decidedBy': _uid,
        'decidedByName': await _myName(),
        'decidedAt': FieldValue.serverTimestamp(),
        'decisionNote': note.trim(),
      });

  /// Stops following a charity. Its shared items disappear for members.
  static Future<void> unfollow(String followDocId) => follows.doc(followDocId).delete();

  // ── Sharing ───────────────────────────────────────────────────────────────

  /// A charity's upcoming events or recent announcements, for leaders to
  /// choose from.
  static Stream<List<Map<String, dynamic>>> watchCharityContent(
      String branchId, String collection) {
    final col = _db.collection('organizations').doc(branchId).collection(collection);
    final q = collection == 'activities'
        ? col.where('dateTime', isGreaterThanOrEqualTo: Timestamp.now()).orderBy('dateTime')
        : col.orderBy('timestamp', descending: true).limit(50);
    return q.snapshots().map((s) => [
          for (final d in s.docs) {'id': d.id, 'path': d.reference.path, ...d.data()}
        ]);
  }

  /// Shows or hides one event / announcement for [orgId]'s members.
  static Future<void> setShared(String path, String orgId, bool shared) =>
      _db.doc(path).update({
        'sharedWithOrgs':
            shared ? FieldValue.arrayUnion([orgId]) : FieldValue.arrayRemove([orgId]),
        sharedByField: orgId,
      });

  // ── What members see ──────────────────────────────────────────────────────

  /// Events (`collection: 'activities'`) or announcements shared with any
  /// organization the signed-in user belongs to, from charities those
  /// organizations are approved to follow. Each map has the item's fields
  /// plus `id`, `orgId` / `orgName` (the charity), `orgLocation`, `orgUrl`,
  /// and `viaOrgId` / `viaOrgName` (the organization it came through).
  static Stream<List<Map<String, dynamic>>> watchShared(String collection) {
    final uid = _uid;
    if (uid == null) return Stream.value(const []);

    late StreamController<List<Map<String, dynamic>>> controller;
    StreamSubscription? userSub, followSub;
    final contentSubs = <String, StreamSubscription>{}; // by branch id
    final itemsByBranch = <String, List<Map<String, dynamic>>>{};
    var myOrgs = <String>[];
    var branchFollowers = <String, Map<String, String>>{}; // branch → orgId → orgName
    var branchNames = <String, String>{};
    var followsLoaded = false;

    void emit() {
      if (myOrgs.isEmpty) return controller.add(const []);
      if (!followsLoaded || !branchFollowers.keys.every(itemsByBranch.containsKey)) return;
      controller.add([for (final b in branchFollowers.keys) ...?itemsByBranch[b]]);
    }

    void watchBranch(String branchId) {
      contentSubs.remove(branchId)?.cancel();
      final followers = branchFollowers[branchId]!;
      contentSubs[branchId] = _db
          .collection('organizations')
          .doc(branchId)
          .collection(collection)
          .where('sharedWithOrgs', arrayContainsAny: followers.keys.take(30).toList())
          .snapshots()
          .listen((snap) async {
        final branch = await OrgDirectory.byId(branchId);
        itemsByBranch[branchId] = [
          for (final d in snap.docs)
            () {
              final data = d.data();
              final via = List<String>.from(data['sharedWithOrgs'] ?? const [])
                  .firstWhere(followers.containsKey, orElse: () => followers.keys.first);
              return {
                'id': d.id,
                'orgId': branchId,
                'orgName': branch?.name ?? branchNames[branchId] ?? '',
                'orgLocation': branch?.data['location'],
                'orgUrl': branch?.data['url'],
                'viaOrgId': via,
                'viaOrgName': followers[via] ?? '',
                ...data,
              };
            }(),
        ];
        emit();
      }, onError: (_) {
        itemsByBranch[branchId] = [];
        emit();
      });
    }

    void watchFollows() {
      followSub?.cancel();
      followsLoaded = false;
      if (myOrgs.isEmpty) {
        branchFollowers = {};
        for (final s in contentSubs.values) {
          s.cancel();
        }
        contentSubs.clear();
        itemsByBranch.clear();
        emit();
        return;
      }
      followSub = follows
          .where('orgId', whereIn: myOrgs.take(30).toList())
          .snapshots()
          .listen((snap) {
        final next = <String, Map<String, String>>{};
        for (final d in snap.docs) {
          final f = d.data();
          if (f['status'] != ApplicationStatus.approved) continue;
          final b = f['branchId'] as String;
          next.putIfAbsent(b, () => {})[f['orgId'] as String] = (f['orgName'] ?? '').toString();
          branchNames[b] = (f['branchName'] ?? '').toString();
        }
        // Restart a branch's listener when the set of organizations changes.
        for (final b in branchFollowers.keys.toList()) {
          final same = next[b] != null &&
              next[b]!.keys.toSet().containsAll(branchFollowers[b]!.keys) &&
              branchFollowers[b]!.keys.toSet().containsAll(next[b]!.keys);
          if (!same) {
            contentSubs.remove(b)?.cancel();
            itemsByBranch.remove(b);
          }
        }
        branchFollowers = next;
        followsLoaded = true;
        for (final b in next.keys) {
          if (!contentSubs.containsKey(b)) watchBranch(b);
        }
        emit();
      }, onError: controller.addError);
    }

    controller = StreamController<List<Map<String, dynamic>>>(
      onListen: () {
        userSub = _db.collection('users').doc(uid).snapshots().listen((s) {
          final next = List<String>.from(s.data()?[userField] ?? const [])..sort();
          if (next.join(',') == myOrgs.join(',') && followSub != null) return;
          myOrgs = next;
          watchFollows();
        }, onError: controller.addError);
      },
      onCancel: () async {
        await userSub?.cancel();
        await followSub?.cancel();
        for (final s in contentSubs.values) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}
