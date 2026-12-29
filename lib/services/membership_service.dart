import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:typed_data';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/session.dart';

/// Status of an application (to a charity, or to join an organization).
class ApplicationStatus {
  static const pending = 'pending';
  static const approved = 'approved';
  static const denied = 'denied';
}

/// The signed-in user's standing with one charity.
typedef MyApplication = ({String? status, String note});

/// Applying to volunteer with a charity (a branch, `organizations/{id}`).
///
/// A volunteer no longer joins a charity with one tap. They send an
/// application (`charityApplications/{branchId}_{uid}`) with a photo taken
/// on the spot, contact details, zip code, date of birth and, if under 18, a
/// parent or guardian and an emergency contact (optional for adults). The charity's admins
/// approve or decline it; approval adds the charity to the volunteer's
/// `users/{uid}.orgs`, which is what lets them see its events and
/// announcements. People already in `orgs` count as approved.
class MembershipService {
  MembershipService._();

  static FirebaseFirestore get _db => Session.db;
  static CollectionReference<Map<String, dynamic>> get applications =>
      _db.collection('charityApplications');

  static String applicationId(String branchId, String uid) => '${branchId}_$uid';

  static const minimumAge = 13;
  static const adultAge = 18;

  /// Whole years between [dob] and today.
  static int ageOn(DateTime dob, [DateTime? today]) {
    final t = today ?? DateTime.now();
    var age = t.year - dob.year;
    if (t.month < dob.month || (t.month == dob.month && t.day < dob.day)) age--;
    return age;
  }

  /// Verification photos, stored in the database (`verificationPhotos/{id}`)
  /// as small JPEGs rather than in Firebase Storage. Only the person and
  /// the staff or leaders reviewing them can read one.
  static CollectionReference<Map<String, dynamic>> get photos =>
      _db.collection('verificationPhotos');

  /// Largest photo the database will take (a document's limit is 1 MB).
  static const maxPhotoBytes = 700 * 1024;

  /// Saves a verification photo as `{key}_{uid}` and returns its id.
  /// [branchName] or [orgId] says who may look at it.
  static Future<String> savePhoto(File photo, String key,
      {String? branchName, String? orgId}) async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) throw StateError('Not signed in');
    final bytes = await photo.readAsBytes();
    if (bytes.length > maxPhotoBytes) {
      throw StateError('That photo is too large. Please take it again.');
    }
    final id = '${key}_$uid';
    await photos.doc(id).set({
      'uid': uid,
      'image': Blob(bytes),
      'contentType': 'image/jpeg',
      if (branchName != null) 'branchName': branchName,
      if (orgId != null) 'orgId': orgId,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return id;
  }

  /// Photos already loaded, by profile and [loadPhoto]'s id and version.
  /// Only successes are kept, so a failed load can always be tried again.
  static final Map<String, Uint8List> _photoCache = {};

  /// The photo's bytes. [version] (e.g. when the application was sent) makes
  /// sure a retaken photo isn't mistaken for the old one. Tries a few times,
  /// then throws with the reason.
  static Future<Uint8List> loadPhoto(String id, {Object? version}) async {
    final key = '${Session.app.name}/$id/$version';
    final cached = _photoCache[key];
    if (cached != null) return cached;
    for (var attempt = 1;; attempt++) {
      try {
        final doc = await photos
            .doc(id)
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 20));
        final image = doc.data()?['image'];
        if (image is! Blob || image.bytes.isEmpty) {
          throw StateError('No photo was saved with this application.');
        }
        return _photoCache[key] = Uint8List.fromList(image.bytes);
      } on StateError {
        rethrow;
      } catch (_) {
        if (attempt >= 3) rethrow;
        await Future.delayed(Duration(seconds: attempt));
      }
    }
  }

  /// Live status of the signed-in user with [branch]: approved if they're a
  /// member, otherwise their application's status (null if none) and the
  /// admin's note when declined.
  static Stream<MyApplication> watchMine(Branch branch) {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return Stream.value((status: null, note: ''));
    late StreamController<MyApplication> controller;
    StreamSubscription? userSub, appSub;
    bool? member;
    Map<String, dynamic>? app;
    var appLoaded = false;
    void emit() {
      if (member == null || !appLoaded) return;
      if (member!) {
        controller.add((status: ApplicationStatus.approved, note: ''));
      } else {
        var status = app?['status'] as String?;
        // Approved but no longer a member (left, or was removed): apply again.
        if (status == ApplicationStatus.approved) status = null;
        controller.add((status: status, note: (app?['decisionNote'] ?? '').toString()));
      }
    }

    controller = StreamController<MyApplication>(
      onListen: () {
        userSub = _db.collection('users').doc(uid).snapshots().listen((s) {
          member = List<String>.from(s.data()?['orgs'] ?? const []).contains(branch.name);
          emit();
        }, onError: controller.addError);
        appSub = applications.doc(applicationId(branch.id, uid)).snapshots().listen((s) {
          app = s.data();
          appLoaded = true;
          emit();
        }, onError: (_) {
          appLoaded = true;
          emit();
        });
      },
      onCancel: () async {
        await userSub?.cancel();
        await appSub?.cancel();
      },
    );
    return controller.stream;
  }

  static Future<void> submit({
    required Branch branch,
    required String fullName,
    required String email,
    required String phone,
    required String zip,
    required DateTime dateOfBirth,
    required String emergencyName,
    required String emergencyPhone,
    String guardianName = '',
    String guardianPhone = '',
    String reason = '',
    required File photo,
  }) async {
    final user = Session.auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    final photoId =
        await savePhoto(photo, 'charity_${branch.id}', branchName: branch.name);
    final me = await _db.collection('users').doc(user.uid).get();
    await applications.doc(applicationId(branch.id, user.uid)).set({
      'uid': user.uid,
      'volunteerId': me.data()?['userId'] ?? '',
      'branchId': branch.id,
      'branchName': branch.name,
      'status': ApplicationStatus.pending,
      'fullName': fullName.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'zip': zip.trim(),
      'dateOfBirth': Timestamp.fromDate(dateOfBirth),
      'emergencyName': emergencyName.trim(),
      'emergencyPhone': emergencyPhone.trim(),
      'guardianName': guardianName.trim(),
      'guardianPhone': guardianPhone.trim(),
      'reason': reason.trim(),
      'photoId': photoId,
      'agreedToGuidelines': true,
      'submittedAt': FieldValue.serverTimestamp(),
    });
    // Keep the profile's phone and zip up to date for staff.
    try {
      await _db.collection('users').doc(user.uid).update({
        'phone': phone.trim(),
        'zip': zip.trim(),
        if ((me.data()?['name'] ?? '').toString().trim().isEmpty) 'name': fullName.trim(),
      });
    } catch (_) {}
  }

  static Future<String> _myName() async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return '';
    final me = await _db.collection('users').doc(uid).get();
    return (me.data()?['name'] ?? '').toString();
  }

  /// Approves an application: the volunteer becomes a member of the charity.
  static Future<void> approve(String applicationDocId) async {
    final snap = await applications.doc(applicationDocId).get();
    final app = snap.data();
    if (app == null) throw StateError('This application no longer exists.');
    final batch = _db.batch();
    batch.update(_db.collection('users').doc(app['uid'] as String), {
      'orgs': FieldValue.arrayUnion([app['branchName']]),
    });
    batch.update(snap.reference, {
      'status': ApplicationStatus.approved,
      'decidedBy': Session.auth.currentUser?.uid,
      'decidedByName': await _myName(),
      'decidedAt': FieldValue.serverTimestamp(),
      'decisionNote': '',
    });
    await batch.commit();
  }

  /// Declines an application, with an optional note the volunteer sees.
  static Future<void> deny(String applicationDocId, String note) async =>
      applications.doc(applicationDocId).update({
        'status': ApplicationStatus.denied,
        'decidedBy': Session.auth.currentUser?.uid,
        'decidedByName': await _myName(),
        'decidedAt': FieldValue.serverTimestamp(),
        'decisionNote': note.trim(),
      });

  /// Leaves a charity. Coming back needs a new application.
  static Future<void> leave(Branch branch) async {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return;
    await _db.collection('users').doc(uid).update({
      'orgs': FieldValue.arrayRemove([branch.name]),
    });
    try {
      await applications.doc(applicationId(branch.id, uid)).delete();
    } catch (_) {}
  }

  /// Pending applications, live (callers keep only their own branches).
  static Stream<QuerySnapshot<Map<String, dynamic>>> watchPending() =>
      applications.where('status', isEqualTo: ApplicationStatus.pending).snapshots();
}
