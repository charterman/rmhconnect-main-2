import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/volunteer_service.dart';

/// Thrown when a volunteer asks to join an event they lack a badge for.
class MissingBadgeException implements Exception {
  final List<String> missing;
  MissingBadgeException(this.missing);
  String get message => missing.length == 1
      ? 'This event needs the "${missing.first}" badge. Please ask a staff member.'
      : 'This event needs these badges: ${missing.join(', ')}. Please ask a staff member.';
  @override
  String toString() => message;
}

/// Badge permissions: admins give volunteers badges (e.g. "Kitchen trained",
/// "Background checked"), and an event can require badges before a
/// volunteer may request to join it.
///
/// Data layout:
/// - `badgeTypes/{id}`: `name`: the list of badges admins pick from
/// - `users/{uid}`: `badges`: list of badge names the volunteer holds
///   (only admins may change it; see firestore.rules)
/// - `organizations/{orgId}/activities/{eventId}`: `requiredBadges`: list of
///   badge names needed to join (empty / missing = anyone can join)
class BadgeService {
  BadgeService._();

  static CollectionReference<Map<String, dynamic>> get types =>
      Session.db.collection('badgeTypes');

  /// All badge names admins have created, sorted A-Z.
  static Stream<List<String>> catalog() => types.snapshots().map((q) {
        final names = q.docs
            .map((d) => (d.data()['name'] as String?)?.trim() ?? '')
            .where((n) => n.isNotEmpty)
            .toSet()
            .toList()
          ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
        return names;
      });

  /// Adds a badge to the catalog (one document per name, case-insensitive).
  static Future<void> createType(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final id = clean.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    await types.doc(id).set({
      'name': clean,
      'createdBy': Session.auth.currentUser?.uid,
      'createdAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  static List<String> _list(dynamic v) =>
      v is List ? v.whereType<String>().toList() : <String>[];

  /// Badges a volunteer holds.
  static List<String> heldBy(Map<String, dynamic>? user) => _list(user?['badges']);

  /// Badges an event requires.
  static List<String> requiredFor(Map<String, dynamic>? event) =>
      _list(event?['requiredBadges']);

  /// Required badges the volunteer is missing (case-insensitive).
  static List<String> missing(
      Map<String, dynamic>? user, Map<String, dynamic>? event) {
    final held = heldBy(user).map((b) => b.toLowerCase()).toSet();
    return requiredFor(event)
        .where((b) => !held.contains(b.toLowerCase()))
        .toList();
  }

  /// Gives a volunteer a badge (admins only) and records it in the admin notes.
  static Future<void> grant(String uid, String badge) async {
    final clean = badge.trim();
    if (clean.isEmpty) return;
    await createType(clean);
    await VolunteerService.users.doc(uid).update({
      'badges': FieldValue.arrayUnion([clean]),
    });
    await VolunteerService.addNote(uid, 'Badge given: $clean');
  }

  /// Takes a badge away from a volunteer (admins only).
  static Future<void> revoke(String uid, String badge) async {
    await VolunteerService.users.doc(uid).update({
      'badges': FieldValue.arrayRemove([badge]),
    });
    await VolunteerService.addNote(uid, 'Badge removed: $badge');
  }
}
