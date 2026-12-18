import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';

/// Records what an admin did, for the "Activity History" on their profile.
///
/// Stored as `users/{uid}/history/{type}` with an `action` map of
/// `{entryId: {title, actionuid, timestamp}}`, the shape the admin profile
/// reads. Logging never blocks or fails the action it describes.
class ActivityHistory {
  ActivityHistory._();

  static const events = 'events';
  static const promotions = 'promotions';
  static const announcements = 'announcements';

  static Future<void> log(String type, String title, {String actionUid = ''}) async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return;
    final entryId = Session.db.collection('users').doc().id;
    try {
      await Session.db
          .collection('users')
          .doc(uid)
          .collection('history')
          .doc(type)
          .set({
        'action': {
          entryId: {
            'title': title,
            'actionuid': actionUid,
            'timestamp': FieldValue.serverTimestamp(),
          },
        },
      }, SetOptions(merge: true));
    } catch (_) {
      // History is a convenience; never let it break posting or promoting.
    }
  }
}
