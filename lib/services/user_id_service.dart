import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';

/// Generates and assigns a short, human-readable unique ID to each user
/// (e.g. `RMH-7K3Q9XPA`), stored in the `userId` field of `users/{uid}`.
///
/// The Firebase Auth uid stays the document key; `userId` is the public,
/// shareable identifier shown in the app.
class UserIdService {
  UserIdService._();

  static const String field = 'userId';
  static const String _prefix = 'RMH-';
  static const int _length = 8;
  // No 0/O/1/I/L so IDs are easy to read aloud and type.
  static const String _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static final Random _random = Random.secure();

  static CollectionReference<Map<String, dynamic>> get _users =>
      Session.db.collection('users');

  static String _generate() {
    final buffer = StringBuffer(_prefix);
    for (var i = 0; i < _length; i++) {
      buffer.write(_alphabet[_random.nextInt(_alphabet.length)]);
    }
    return buffer.toString();
  }

  /// Returns a freshly generated ID that no existing user has.
  /// [db] lets sign-up check against the profile being created before it
  /// becomes the one in use.
  static Future<String> generateUnique({FirebaseFirestore? db}) async {
    final users = db?.collection('users') ?? _users;
    for (var attempt = 0; attempt < 10; attempt++) {
      final candidate = _generate();
      final clash =
          await users.where(field, isEqualTo: candidate).limit(1).get();
      if (clash.docs.isEmpty) return candidate;
    }
    throw StateError('Could not generate a unique user ID');
  }

  /// Makes sure `users/{uid}` has a `userId`, assigning one if missing.
  /// Returns the user's ID, or null if the user document doesn't exist.
  static Future<String?> ensureUserId(String uid) async {
    final ref = _users.doc(uid);
    final snap = await ref.get();
    if (!snap.exists) return null;

    final existing = snap.data()?[field];
    if (existing is String && existing.isNotEmpty) return existing;

    final newId = await generateUnique();
    await ref.update({field: newId});
    return newId;
  }
}
