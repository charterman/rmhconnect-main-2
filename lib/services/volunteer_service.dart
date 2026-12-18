import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/badge_service.dart';

/// Event types. Individual shifts count each volunteer as one spot; group
/// events (e.g. Meals from the Heart) count each group as one spot.
class EventType {
  static const individual = 'individual';
  static const group = 'group';

  static String of(Map<String, dynamic>? eventData) =>
      eventData?['eventType'] == group ? group : individual;

  static String label(String type) =>
      type == group ? 'Group event' : 'Individual shift';

  static String spotNoun(String type, int n) => type == group
      ? (n == 1 ? 'group' : 'groups')
      : (n == 1 ? 'volunteer' : 'volunteers');

  /// Suggested default capacity when an admin creates an event.
  static int defaultCapacity(String type) => type == group ? 1 : 5;
}

/// Start and end times of an event (`dateTime`, `endDateTime`). Events
/// without an end time are assumed to last [defaultLength].
class EventTime {
  static const defaultLength = Duration(hours: 1);

  static DateTime? startOf(Map<String, dynamic>? e) =>
      (e?['dateTime'] as Timestamp?)?.toDate();

  static DateTime? endOf(Map<String, dynamic>? e) {
    final end = (e?['endDateTime'] as Timestamp?)?.toDate();
    if (end != null) return end;
    return startOf(e)?.add(defaultLength);
  }

  /// "6:00 PM – 7:00 PM", or with the end date too if it ends on another day.
  static String timeRange(DateTime start, DateTime? end) {
    final t = DateFormat('h:mm a');
    final e = end ?? start.add(defaultLength);
    final sameDay = e.year == start.year && e.month == start.month && e.day == start.day;
    return '${t.format(start)} – ${sameDay ? t.format(e) : DateFormat('MMM d, h:mm a').format(e)}';
  }
}

/// Request states stored in `eventRequests/{id}.status`.
class RequestStatus {
  static const pending = 'pending';
  static const approved = 'approved';
  static const denied = 'denied';
}

class CapacityFullException implements Exception {
  final String message;
  CapacityFullException(this.message);
  @override
  String toString() => message;
}

/// Shared Firestore logic for event sign-up requests, approvals,
/// capacity limits, admin notes, red flags, offline ("dummy") profiles and
/// hours / milestone tracking.
///
/// Data layout:
/// - `users/{uid}`: `isDummy`, `hoursVolunteered`, `shiftsCompleted`,
///   `tutorialSeen`
/// - `users/{uid}/adminNotes/{noteId}`: notes visible to admins only
/// - `adminFlags/{uid}`: `redFlag`, `redFlagReason`, `redFlaggedBy`,
///   `redFlaggedByName`, `redFlaggedAt`. Kept out of `users/{uid}` because
///   every signed-in user can read user profiles (names for messaging),
///   while red flags must stay admin-only.
/// - `organizations/{orgId}/activities/{eventId}`: `eventType`, `capacity`
///   (0 = unlimited), `durationHours`
/// - `organizations/{orgId}/activities/{eventId}/participants/{uid}`:
///   approved volunteers only (unchanged meaning: exists = joined)
/// - `eventRequests/{eventId}_{uid}`: one sign-up request per volunteer/event
/// - `adminAlerts/{id}`: milestone alerts for admins
class VolunteerService {
  VolunteerService._();

  static FirebaseFirestore get _db => Session.db;
  static CollectionReference<Map<String, dynamic>> get users =>
      _db.collection('users');
  static CollectionReference<Map<String, dynamic>> get requests =>
      _db.collection('eventRequests');
  static CollectionReference<Map<String, dynamic>> get alerts =>
      _db.collection('adminAlerts');
  static CollectionReference<Map<String, dynamic>> get flags =>
      _db.collection('adminFlags');

  /// Live red-flag fields for one volunteer (empty map when not flagged).
  static Stream<Map<String, dynamic>> flagOf(String uid) => flags
      .doc(uid)
      .snapshots()
      .map((s) => s.data() ?? const <String, dynamic>{});

  /// Live set of uids that currently have a red flag.
  static Stream<Set<String>> flaggedUids() => flags
      .where('redFlag', isEqualTo: true)
      .snapshots()
      .map((q) => q.docs.map((d) => d.id).toSet());

  /// [user] with its red-flag fields taken from [flag] instead of the user
  /// profile (which no longer stores them).
  static Map<String, dynamic> withFlag(
      Map<String, dynamic> user, Map<String, dynamic> flag) {
    return {...user}
      ..removeWhere((k, _) => k.startsWith('redFlag'))
      ..addAll(flag);
  }

  static const List<int> shiftMilestones = [1, 5, 10, 25, 50, 100, 250];
  static const List<int> hourMilestones = [10, 25, 50, 100, 250, 500, 1000];

  static DocumentReference<Map<String, dynamic>> eventRef(
          String orgId, String eventId) =>
      _db
          .collection('organizations')
          .doc(orgId)
          .collection('activities')
          .doc(eventId);

  static DocumentReference<Map<String, dynamic>> participantRef(
          String orgId, String eventId, String uid) =>
      eventRef(orgId, eventId).collection('participants').doc(uid);

  static String requestId(String eventId, String uid) => '${eventId}_$uid';

  static Future<String?> orgIdForName(String orgName) async {
    final q = await _db
        .collection('organizations')
        .where('name', isEqualTo: orgName)
        .limit(1)
        .get();
    return q.docs.isEmpty ? null : q.docs.first.id;
  }

  static Future<String> _currentAdminName() async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return 'Admin';
    final doc = await users.doc(uid).get();
    return (doc.data()?['name'] as String?)?.trim().isNotEmpty == true
        ? doc.data()!['name'] as String
        : 'Admin';
  }

  // ── Capacity ──────────────────────────────────────────────────────────────

  static int capacityOf(Map<String, dynamic>? eventData) {
    final c = eventData?['capacity'];
    return c is num ? c.toInt() : 0;
  }

  static Future<int> filledSpots(String orgId, String eventId) async {
    final agg =
        await eventRef(orgId, eventId).collection('participants').count().get();
    return agg.count ?? 0;
  }

  /// Spots remaining, or null when the event has no limit.
  static Future<int?> spotsLeft(
      String orgId, String eventId, Map<String, dynamic>? eventData) async {
    final cap = capacityOf(eventData);
    if (cap <= 0) return null;
    final filled = await filledSpots(orgId, eventId);
    return (cap - filled).clamp(0, cap);
  }

  // ── Event sign-up requests (volunteer side) ───────────────────────────────

  static Future<void> requestToJoin({
    required String orgId,
    required String eventId,
    required Map<String, dynamic> eventData,
    String? groupName,
    int? groupSize,
  }) async {
    final user = Session.auth.currentUser;
    if (user == null) throw StateError('Not signed in');

    final left = await spotsLeft(orgId, eventId, eventData);
    if (left != null && left <= 0) {
      throw CapacityFullException('This event is full.');
    }

    final userDoc = await users.doc(user.uid).get();
    final data = userDoc.data() ?? {};
    final missingBadges = BadgeService.missing(data, eventData);
    if (missingBadges.isNotEmpty) throw MissingBadgeException(missingBadges);
    final orgDoc = await _db.collection('organizations').doc(orgId).get();
    final type = EventType.of(eventData);

    await requests.doc(requestId(eventId, user.uid)).set({
      'orgId': orgId,
      'orgName': orgDoc.data()?['name'] ?? '',
      'eventId': eventId,
      'eventTitle': eventData['title'] ?? 'Event',
      'eventDateTime': eventData['dateTime'],
      'eventType': type,
      'uid': user.uid,
      'volunteerId': data[UserIdService.field] ?? '',
      'name': data['name'] ?? '',
      'email': user.email ?? data['email'] ?? '',
      'pfp': data['profileImageUrl'] ?? 'null',
      if (type == EventType.group) 'groupName': groupName ?? '',
      if (type == EventType.group) 'groupSize': groupSize ?? 1,
      'status': RequestStatus.pending,
      'requestedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Withdraws a pending request, or leaves an event the volunteer was
  /// approved for.
  static Future<void> withdraw(String orgId, String eventId) async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return;
    await participantRef(orgId, eventId, uid).delete();
    try {
      await requests.doc(requestId(eventId, uid)).delete();
    } catch (_) {
      // Older sign-ups have no request document.
    }
  }

  // ── Event sign-up requests (admin side) ───────────────────────────────────

  /// Approves a request if the event still has room. Throws
  /// [CapacityFullException] when it is full.
  static Future<void> approveRequest(String requestDocId) async {
    final reqSnap = await requests.doc(requestDocId).get();
    final req = reqSnap.data();
    if (req == null) throw StateError('Request no longer exists');

    final orgId = req['orgId'] as String;
    final eventId = req['eventId'] as String;
    final uid = req['uid'] as String;

    final eventSnap = await eventRef(orgId, eventId).get();
    final eventData = eventSnap.data();
    final left = await spotsLeft(orgId, eventId, eventData);
    if (left != null && left <= 0) {
      final type = EventType.of(eventData);
      throw CapacityFullException(
          'Event is full (${capacityOf(eventData)} ${EventType.spotNoun(type, capacityOf(eventData))}).');
    }

    final batch = _db.batch();
    batch.set(participantRef(orgId, eventId, uid), {
      'userId': uid,
      'volunteerId': req['volunteerId'] ?? '',
      'joinedAt': FieldValue.serverTimestamp(),
      'userEmail': req['email'],
      'name': req['name'],
      'pfp': req['pfp'] ?? 'null',
      if (req['groupName'] != null) 'groupName': req['groupName'],
      if (req['groupSize'] != null) 'groupSize': req['groupSize'],
    });
    batch.update(requests.doc(requestDocId), {
      'status': RequestStatus.approved,
      'decidedBy': Session.auth.currentUser?.uid,
      'decidedAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  static Future<void> denyRequest(String requestDocId) async {
    await requests.doc(requestDocId).update({
      'status': RequestStatus.denied,
      'decidedBy': Session.auth.currentUser?.uid,
      'decidedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Admin signs a volunteer (usually an offline profile) straight onto an
  /// event, respecting capacity.
  static Future<void> addParticipantDirectly({
    required String orgId,
    required String eventId,
    required String uid,
  }) async {
    final eventSnap = await eventRef(orgId, eventId).get();
    final left = await spotsLeft(orgId, eventId, eventSnap.data());
    if (left != null && left <= 0) {
      throw CapacityFullException('This event is full.');
    }
    final userData = (await users.doc(uid).get()).data() ?? {};
    await participantRef(orgId, eventId, uid).set({
      'userId': uid,
      'volunteerId': userData[UserIdService.field] ?? '',
      'joinedAt': FieldValue.serverTimestamp(),
      'userEmail': userData['email'],
      'name': userData['name'] ?? '',
      'pfp': userData['profileImageUrl'] ?? 'null',
      'addedByAdmin': Session.auth.currentUser?.uid,
    });
  }

  static Future<void> removeParticipant(
      String orgId, String eventId, String uid) async {
    await participantRef(orgId, eventId, uid).delete();
    try {
      await requests.doc(requestId(eventId, uid)).delete();
    } catch (_) {}
  }

  // ── Hours, shifts and milestones ──────────────────────────────────────────

  /// Marks a participant as attended, credits their hours and shift count,
  /// and raises an admin alert for every milestone crossed. Returns the
  /// milestone labels reached (empty if none, or if already recorded).
  static Future<List<String>> recordAttendance({
    required String orgId,
    required String eventId,
    required String uid,
    required num hours,
    required String eventTitle,
  }) async {
    final pRef = participantRef(orgId, eventId, uid);
    final uRef = users.doc(uid);

    return _db.runTransaction<List<String>>((tx) async {
      final pSnap = await tx.get(pRef);
      if (!pSnap.exists || pSnap.data()?['attended'] == true) return [];
      final uSnap = await tx.get(uRef);
      final u = uSnap.data() ?? {};

      final oldHours = (u['hoursVolunteered'] as num?) ?? 0;
      final oldShifts = (u['shiftsCompleted'] as num?)?.toInt() ?? 0;
      final newHours = oldHours + hours;
      final newShifts = oldShifts + 1;

      tx.update(uRef, {
        'hoursVolunteered': newHours,
        'shiftsCompleted': newShifts,
      });
      tx.update(pRef, {
        'attended': true,
        'attendedAt': FieldValue.serverTimestamp(),
        'hoursCredited': hours,
      });

      final reached = <String>[];
      void alert(String kind, int value, String label) {
        reached.add(label);
        tx.set(alerts.doc(), {
          'type': 'milestone',
          'kind': kind,
          'value': value,
          'label': label,
          'uid': uid,
          'volunteerId': u[UserIdService.field] ?? '',
          'name': u['name'] ?? '',
          'eventTitle': eventTitle,
          'createdAt': FieldValue.serverTimestamp(),
          'dismissed': false,
        });
      }

      for (final m in shiftMilestones) {
        if (oldShifts < m && newShifts >= m) {
          alert('shifts', m, m == 1 ? 'First shift' : '$m shifts');
        }
      }
      for (final m in hourMilestones) {
        if (oldHours < m && newHours >= m) alert('hours', m, '$m hours');
      }
      return reached;
    });
  }

  static Future<void> dismissAlert(String alertId) =>
      alerts.doc(alertId).update({
        'dismissed': true,
        'dismissedBy': Session.auth.currentUser?.uid,
        'dismissedAt': FieldValue.serverTimestamp(),
      });

  // ── Hosts ─────────────────────────────────────────────────────────────────
  //
  // Admins and super admins can sign up to host (chair / guide) an event.
  // Hosts are stored on the event as `hosts.{uid}: {name, role, since}` and
  // do not take volunteer spots.

  /// The event's hosts as (uid, name, role) — role is 'admin' or 'super_admin'.
  static List<({String uid, String name, String role})> hostsOf(
      Map<String, dynamic>? event) {
    final raw = event?['hosts'];
    if (raw is! Map) return [];
    final hosts = raw.entries.map((e) {
      final v = e.value is Map ? e.value as Map : const {};
      return (
        uid: e.key.toString(),
        name: (v['name'] ?? 'Admin').toString(),
        role: (v['role'] ?? 'admin').toString(),
      );
    }).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return hosts;
  }

  static String hostRoleLabel(String role) =>
      role == 'super_admin' ? 'Super admin' : 'Admin';

  /// "Hosted by Fish (Admin), Man (Super admin)", or '' if no hosts.
  static String hostedByLine(Map<String, dynamic>? event) {
    final hosts = hostsOf(event);
    if (hosts.isEmpty) return '';
    return 'Hosted by ${hosts.map((h) => '${h.name} (${hostRoleLabel(h.role)})').join(', ')}';
  }

  static bool isHost(Map<String, dynamic>? event, [String? uid]) {
    final me = uid ?? Session.auth.currentUser?.uid;
    final raw = event?['hosts'];
    return me != null && raw is Map && raw.containsKey(me);
  }

  /// Every branch's copy of the event at [orgId]/[eventId] (an event posted
  /// to several branches is stored once per branch), the given one first.
  /// Copies share a `postGroupId`; older posts without one are matched on
  /// title, start time and description.
  static Future<List<({String orgId, String orgName, String eventId})>>
      copiesOf(String orgId, String eventId) async {
    final event = (await eventRef(orgId, eventId).get()).data();
    final orgs = await _db.collection('organizations').get();
    final nameOf = {
      for (final o in orgs.docs) o.id: (o.data()['name'] ?? '').toString()
    };
    final result = [(orgId: orgId, orgName: nameOf[orgId] ?? '', eventId: eventId)];
    if (event == null) return result;
    final group = event['postGroupId'];
    for (final o in orgs.docs) {
      Query<Map<String, dynamic>> q =
          _db.collection('organizations').doc(o.id).collection('activities');
      if (group is String && group.isNotEmpty) {
        q = q.where('postGroupId', isEqualTo: group);
      } else {
        if (event['title'] == null || event['dateTime'] == null) continue;
        q = q
            .where('title', isEqualTo: event['title'])
            .where('dateTime', isEqualTo: event['dateTime']);
      }
      for (final d in (await q.get()).docs) {
        if (o.id == orgId && d.id == eventId) continue;
        if (group is! String && d.data()['description'] != event['description']) {
          continue;
        }
        result.add((orgId: o.id, orgName: nameOf[o.id] ?? '', eventId: d.id));
      }
    }
    return result;
  }

  /// Hosts (or stops hosting) an event on every branch it was posted to.
  static Future<void> setHostingEverywhere(
      String orgId, String eventId, bool hosting) async {
    final copies = await copiesOf(orgId, eventId);
    await setHosting(
        copies.map((c) => (orgId: c.orgId, eventId: c.eventId)).toList(),
        hosting);
  }

  /// Adds or removes the signed-in admin as a host of each given event copy
  /// (an event posted to several branches has one copy per branch).
  static Future<void> setHosting(
      List<({String orgId, String eventId})> copies, bool hosting) async {
    final me = Session.auth.currentUser?.uid;
    if (me == null) return;
    final entry = hosting
        ? {
            'name': await _currentAdminName(),
            'role': await currentUserIsSuperAdmin() ? 'super_admin' : 'admin',
            'since': FieldValue.serverTimestamp(),
          }
        : null;
    final batch = _db.batch();
    for (final c in copies) {
      batch.update(eventRef(c.orgId, c.eventId),
          {'hosts.$me': hosting ? entry : FieldValue.delete()});
    }
    await batch.commit();
  }

  // ── Admin notes and red flags ─────────────────────────────────────────────

  static CollectionReference<Map<String, dynamic>> notesOf(String uid) =>
      users.doc(uid).collection('adminNotes');

  static Future<void> addNote(String uid, String text,
      {bool isFlag = false}) async {
    await notesOf(uid).add({
      'text': text.trim(),
      'authorUid': Session.auth.currentUser?.uid,
      'authorName': await _currentAdminName(),
      'createdAt': FieldValue.serverTimestamp(),
      'isFlag': isFlag,
    });
  }

  /// Changes the text of a note. Only the note's author is offered this.
  static Future<void> updateNote(String uid, String noteId, String text) =>
      notesOf(uid).doc(noteId).update({
        'text': text.trim(),
        'editedAt': FieldValue.serverTimestamp(),
      });

  /// Deletes a note. Only the note's author is offered this.
  static Future<void> deleteNote(String uid, String noteId) =>
      notesOf(uid).doc(noteId).delete();

  /// True if the signed-in user is a super admin (role 'super_admin', or a
  /// role map with a 'super_admin' value).
  static Future<bool> currentUserIsSuperAdmin() async {
    final me = Session.auth.currentUser?.uid;
    if (me == null) return false;
    final role = (await users.doc(me).get()).data()?['role'];
    if (role is String) return role == 'super_admin';
    if (role is Map) return role.values.any((v) => v.toString() == 'super_admin');
    return false;
  }

  /// Whether the signed-in admin may edit or remove this volunteer's red
  /// flag: the admin who added it, a super admin, or anyone for older flags
  /// that don't record who added them.
  static Future<bool> canManageRedFlag(Map<String, dynamic> volunteer) async {
    final by = volunteer['redFlaggedBy'] as String?;
    if (by == null || by == Session.auth.currentUser?.uid) return true;
    return currentUserIsSuperAdmin();
  }

  /// Changes the reason on an existing red flag.
  static Future<void> updateRedFlagReason(String uid, String reason) async {
    await flags.doc(uid).update({'redFlagReason': reason.trim()});
    await addNote(
      uid,
      'Red flag reason changed${reason.trim().isEmpty ? '' : ': ${reason.trim()}'}',
      isFlag: true,
    );
  }

  static Future<void> setRedFlag(String uid, bool flagged,
      {String reason = ''}) async {
    if (flagged) {
      await flags.doc(uid).set({
        'redFlag': true,
        'redFlagReason': reason.trim(),
        'redFlaggedByName': await _currentAdminName(),
        'redFlaggedBy': Session.auth.currentUser?.uid,
        'redFlaggedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await flags.doc(uid).delete();
    }
    await addNote(
      uid,
      flagged
          ? 'Red flag added${reason.trim().isEmpty ? '' : ': ${reason.trim()}'}'
          : 'Red flag removed',
      isFlag: true,
    );
  }

  // ── Offline ("dummy") volunteer profiles ──────────────────────────────────

  /// Creates a volunteer profile with no login, for people without a phone or
  /// computer. Returns the new user document id.
  static Future<String> createOfflineVolunteer({
    required String name,
    required String orgName,
    String phone = '',
    String email = '',
    String note = '',
  }) async {
    final ref = users.doc();
    await ref.set({
      'name': name.trim(),
      'phone': phone.trim(),
      'email': email.trim(),
      'isDummy': true,
      'role': <String, dynamic>{},
      'orgs': [orgName],
      'location': orgName,
      'profileImageUrl': null,
      'tutorialSeen': true,
      'createdBy': Session.auth.currentUser?.uid,
      'createdAt': FieldValue.serverTimestamp(),
      UserIdService.field: await UserIdService.generateUnique(),
    });
    if (note.trim().isNotEmpty) await addNote(ref.id, note);
    return ref.id;
  }
}
