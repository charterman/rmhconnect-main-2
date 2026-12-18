import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:rmhconnect/firebase_options.dart';

/// The Firebase connection for the profile in use.
///
/// Each signed-in profile has its own [FirebaseApp]. Firebase keeps every
/// app's login on its own (in the iOS Keychain / Android storage), so
/// switching profiles just changes which app the rest of the code talks to.
/// No passwords are stored by this app.
///
/// Use [Session.auth], [Session.db] and [Session.storage] everywhere instead
/// of `FirebaseAuth.instance`, `FirebaseFirestore.instance` and
/// `FirebaseStorage.instance`.
class Session {
  Session._();

  static const String defaultAppName = defaultFirebaseAppName;

  static FirebaseApp? _current;

  /// An app being signed into from "Add profile". Login and sign-up use it,
  /// and it only becomes [_current] once sign-in succeeds, so backing out of
  /// the login screen leaves the current profile untouched.
  static FirebaseApp? _pending;

  static FirebaseApp get app => _current ?? Firebase.app();
  static FirebaseAuth get auth => FirebaseAuth.instanceFor(app: app);
  static FirebaseFirestore get db => FirebaseFirestore.instanceFor(app: app);
  static FirebaseStorage get storage => FirebaseStorage.instanceFor(app: app);

  /// The app the login and sign-up screens should use.
  static FirebaseApp get signInApp => _pending ?? app;
  static FirebaseAuth get signInAuth => FirebaseAuth.instanceFor(app: signInApp);
  static FirebaseFirestore get signInDb =>
      FirebaseFirestore.instanceFor(app: signInApp);

  static bool get isAddingProfile => _pending != null;

  /// Makes sure the default app exists (the app has historically signed
  /// users in on it, so existing sessions keep working).
  static Future<void> ensureDefaultApp() async {
    try {
      Firebase.app();
    } catch (_) {
      await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    }
  }

  /// Returns the app called [name], starting it (and restoring its saved
  /// login) if needed.
  static Future<FirebaseApp> appNamed(String name) async {
    if (name == defaultAppName) {
      await ensureDefaultApp();
      return Firebase.app();
    }
    try {
      return Firebase.app(name);
    } catch (_) {
      // Use the default app's project, so every profile talks to the same
      // Firebase project as the main login. On iOS/Android the default app
      // comes from GoogleService-Info.plist / google-services.json, which can
      // differ from DefaultFirebaseOptions.
      await ensureDefaultApp();
      final app = await Firebase.initializeApp(
          name: name, options: Firebase.app().options);
      // Wait for Firebase to restore this app's saved login.
      try {
        await FirebaseAuth.instanceFor(app: app)
            .authStateChanges()
            .first
            .timeout(const Duration(seconds: 3));
      } catch (_) {}
      return app;
    }
  }

  static User? userOf(FirebaseApp app) =>
      FirebaseAuth.instanceFor(app: app).currentUser;

  static void use(FirebaseApp app) {
    _current = app;
    _pending = null;
  }

  /// Starts "Add profile": login / sign-up will sign into [app], or a fresh
  /// app if none is given.
  static Future<void> beginAddProfile([FirebaseApp? app]) async {
    await cancelAddProfile();
    _pending = app ??
        await appNamed('profile_${DateTime.now().millisecondsSinceEpoch}');
  }

  /// Drops an unfinished "Add profile" (the user backed out of login).
  static Future<void> cancelAddProfile() async {
    final p = _pending;
    _pending = null;
    if (p == null || p == _current) return;
    if (userOf(p) == null) await discard(p);
  }

  /// Signs an app out and, unless it is the default app, removes it.
  static Future<void> discard(FirebaseApp app) async {
    try {
      await FirebaseAuth.instanceFor(app: app).signOut();
    } catch (_) {}
    if (app.name != defaultAppName && app != _current) {
      try {
        await app.delete();
      } catch (_) {}
    }
  }

  /// Called after login / sign-up succeeds: the signed-in app becomes the
  /// current one. Returns it.
  static FirebaseApp finishSignIn() {
    final app = signInApp;
    use(app);
    return app;
  }
}
