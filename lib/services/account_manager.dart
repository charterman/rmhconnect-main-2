import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:rmhconnect/login_screen.dart';
import 'package:rmhconnect/services/auth_routing.dart';
import 'package:rmhconnect/services/session.dart';

/// Root navigator, so account switching can change screens after async work
/// even when the widget that started it is gone.
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// A profile this device is signed into.
class SavedAccount {
  final String uid;
  final String email;
  final String name;

  /// Name of the Firebase app holding this profile's login.
  final String appName;

  /// False if Firebase ended this profile's login (password changed, account
  /// disabled...): switching to it asks the user to log in again.
  final bool signedIn;

  const SavedAccount({
    required this.uid,
    required this.email,
    required this.name,
    required this.appName,
    this.signedIn = true,
  });

  String get displayName => name.trim().isNotEmpty ? name : email;

  Map<String, dynamic> toJson() =>
      {'uid': uid, 'email': email, 'name': name, 'app': appName};
}

/// Keeps the list of profiles signed in on this device and switches between
/// them.
///
/// Each profile lives in its own Firebase app (see [Session]); Firebase keeps
/// each one signed in. This class only stores which profiles exist and which
/// app holds each one — never a password. Removing a profile signs its app
/// out, so it has to be logged into again to be used.
class AccountManager {
  AccountManager._();

  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _listKey = 'profiles_v2';
  static const String _activeKey = 'active_profile_app';

  static NavigatorState? get _nav => appNavigatorKey.currentState;
  static String? get currentUid => Session.auth.currentUser?.uid;

  // ── Storage ───────────────────────────────────────────────────────────────

  static Future<List<Map<String, dynamic>>> _readRaw() async {
    try {
      final raw = await _storage.read(key: _listKey);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeRaw(List<Map<String, dynamic>> list) =>
      _storage.write(key: _listKey, value: jsonEncode(list));

  /// Removes data left by the earlier version of this feature, which kept
  /// passwords in secure storage.
  static Future<void> _clearLegacyPasswords() async {
    try {
      final old = await _storage.read(key: 'saved_accounts_v1');
      if (old == null) return;
      for (final e in (jsonDecode(old) as List)) {
        await _storage.delete(key: 'saved_account_pw_${(e as Map)['uid']}');
      }
      await _storage.delete(key: 'saved_accounts_v1');
    } catch (_) {}
  }

  // ── Startup ───────────────────────────────────────────────────────────────

  /// Starts every saved profile's Firebase app and makes the last-used
  /// profile current. Call once before the first screen.
  static Future<void> restore() async {
    await Session.ensureDefaultApp();
    await _clearLegacyPasswords();
    final active = await _storage.read(key: _activeKey);
    FirebaseApp? activeApp;
    for (final j in await _readRaw()) {
      final app = await Session.appNamed(j['app'] as String);
      if (j['app'] == active) activeApp = app;
    }
    await _dropDuplicateProfiles(active);
    if (activeApp != null && Session.userOf(activeApp) != null) {
      Session.use(activeApp);
      return;
    }
    // Fall back to any profile that is still signed in.
    for (final j in await _readRaw()) {
      final app = await Session.appNamed(j['app'] as String);
      if (Session.userOf(app) != null) {
        Session.use(app);
        await _storage.write(key: _activeKey, value: app.name);
        return;
      }
    }
    Session.use(Firebase.app());
  }

  /// Keeps one saved profile per email. When the same email is saved more
  /// than once (e.g. an account that was recreated with a new uid), keeps the
  /// one that is still signed in — preferring the active one — and signs the
  /// others out.
  static Future<void> _dropDuplicateProfiles(String? active) async {
    final list = await _readRaw();
    final byEmail = <String, List<Map<String, dynamic>>>{};
    for (final j in list) {
      final email = ((j['email'] as String?) ?? '').toLowerCase();
      if (email.isEmpty) continue;
      byEmail.putIfAbsent(email, () => []).add(j);
    }
    final drop = <Map<String, dynamic>>[];
    final keptApps = <String>{};
    for (final group in byEmail.values.where((g) => g.length > 1)) {
      Future<int> score(Map<String, dynamic> j) async {
        final app = await Session.appNamed(j['app'] as String);
        final signedIn = Session.userOf(app)?.uid == j['uid'];
        return (signedIn ? 2 : 0) + (j['app'] == active ? 1 : 0);
      }
      var keep = group.first;
      var best = await score(keep);
      for (final j in group.skip(1)) {
        final s = await score(j);
        if (s > best) {
          keep = j;
          best = s;
        }
      }
      keptApps.add(keep['app'] as String);
      drop.addAll(group.where((j) => !identical(j, keep)));
    }
    if (drop.isEmpty) return;
    for (final j in drop) {
      if (j['app'] != active && !keptApps.contains(j['app'])) {
        await Session.discard(await Session.appNamed(j['app'] as String));
      }
    }
    list.removeWhere((j) => drop.any((d) => identical(d, j)));
    await _writeRaw(list);
  }

  // ── Profiles list ─────────────────────────────────────────────────────────

  /// Every saved profile, with the one in use first.
  static Future<List<SavedAccount>> accounts() async {
    final cur = currentUid;
    final result = <SavedAccount>[];
    for (final j in await _readRaw()) {
      final appName = j['app'] as String;
      final app = await Session.appNamed(appName);
      result.add(SavedAccount(
        uid: j['uid'] as String,
        email: (j['email'] as String?) ?? '',
        name: (j['name'] as String?) ?? '',
        appName: appName,
        signedIn: Session.userOf(app)?.uid == j['uid'],
      ));
    }
    result.sort((a, b) => (a.uid == cur ? 0 : 1).compareTo(b.uid == cur ? 0 : 1));
    return result;
  }

  /// Saves the profile in use (or updates its name). Also adds people who
  /// were signed in before multi-profile support existed.
  static Future<void> rememberCurrent({String name = ''}) async {
    final user = Session.auth.currentUser;
    if (user == null) return;
    final list = await _readRaw();
    final i = list.indexWhere((j) => j['uid'] == user.uid);
    final entry = {
      'uid': user.uid,
      'email': user.email ?? '',
      'name': name.isNotEmpty ? name : (i >= 0 ? list[i]['name'] ?? '' : ''),
      'app': Session.app.name,
    };
    if (i >= 0) {
      list[i] = entry;
    } else {
      list.add(entry);
    }
    await _writeRaw(list);
    await _storage.write(key: _activeKey, value: Session.app.name);
  }

  /// Called by login and sign-up once Firebase accepts the user: makes the
  /// newly signed-in app current and saves it as a profile. If this account
  /// was already saved under another app, that older app is dropped.
  static Future<void> finishSignIn({String name = ''}) async {
    final app = Session.finishSignIn();
    final user = Session.userOf(app);
    final uid = user?.uid;
    if (uid == null) return;
    final email = (user?.email ?? '').toLowerCase();
    // The same person can be saved under an older uid (e.g. an account that
    // was recreated), so a matching email counts as the same profile too.
    bool sameProfile(Map<String, dynamic> j) =>
        j['uid'] == uid ||
        (email.isNotEmpty &&
            ((j['email'] as String?) ?? '').toLowerCase() == email);
    final list = await _readRaw();
    for (final j in list.where((j) => sameProfile(j) && j['app'] != app.name)) {
      await Session.discard(await Session.appNamed(j['app'] as String));
    }
    list.removeWhere(sameProfile);
    await _writeRaw(list);
    await rememberCurrent(name: name);
  }

  /// Removes profiles from the list and signs their apps out.
  static Future<void> _forget(Iterable<String> uids) async {
    final drop = uids.toSet();
    final list = await _readRaw();
    for (final j in list.where((j) => drop.contains(j['uid']))) {
      final app = await Session.appNamed(j['app'] as String);
      if (app == Session.app) {
        await Session.auth.signOut();
      } else {
        await Session.discard(app);
      }
    }
    list.removeWhere((j) => drop.contains(j['uid']));
    await _writeRaw(list);
  }

  // ── Navigation helpers ────────────────────────────────────────────────────

  static Future<void> _goHomeForCurrentUser() async {
    final user = Session.auth.currentUser;
    if (user == null) return _goToLogin();
    final doc = await Session.db.collection('users').doc(user.uid).get();
    await rememberCurrent(name: (doc.data()?['name'] as String?) ?? '');
    final ctx = appNavigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) return;
    routeSignedInUser(ctx, doc.data());
  }

  static void _goToLogin() =>
      _nav?.pushNamedAndRemoveUntil('/login', (_) => false);

  /// "Add profile" → log in. Signing in happens on a separate app, so the
  /// current profile is untouched if the user backs out.
  static Future<void> addProfileWithLogin({String? email, String? message}) async {
    await Session.beginAddProfile();
    await _nav?.push(MaterialPageRoute(
      builder: (_) => LoginPage(initialEmail: email, notice: message),
    ));
  }

  /// "Add profile" → create a new account.
  static Future<void> addProfileWithSignup() async {
    await Session.beginAddProfile();
    await _nav?.pushNamed('/signup');
  }

  // ── Switching ─────────────────────────────────────────────────────────────

  /// Switches to [account]. If Firebase has ended its login, asks the user to
  /// log in to it again (the current profile stays in use until they do).
  static Future<void> switchTo(SavedAccount account) async {
    if (account.uid == currentUid) return;
    final app = await Session.appNamed(account.appName);
    if (Session.userOf(app)?.uid != account.uid) {
      return addProfileWithLogin(
          email: account.email,
          message: 'Please log in to ${account.displayName} again to switch to it.');
    }
    Session.use(app);
    await _goHomeForCurrentUser();
  }

  /// After the profile in use was logged out, removed or deleted: moves to
  /// the next profile that is still signed in, or to the login / sign-up
  /// screen if there is none.
  static Future<void> continueWithNextAccount() async {
    for (final j in await _readRaw()) {
      final app = await Session.appNamed(j['app'] as String);
      if (Session.userOf(app)?.uid == j['uid']) {
        Session.use(app);
        return _goHomeForCurrentUser();
      }
    }
    // Nobody left: use the default app for the next login.
    final fallback = Firebase.app();
    if (Session.app != fallback) {
      final old = Session.app;
      Session.use(fallback);
      await Session.discard(old);
    }
    if (Session.userOf(fallback) != null) await Session.auth.signOut();
    _goToLogin();
  }

  /// Removes the chosen profiles from this device. If the profile in use is
  /// among them, the next signed-in profile takes over.
  static Future<void> removeProfiles(Iterable<String> uids) async {
    final set = uids.toSet();
    final removingCurrent = set.contains(currentUid);
    await _forget(set);
    if (removingCurrent) await continueWithNextAccount();
  }

  /// Logs out of the profile in use (removing it from this device).
  static Future<void> logOutCurrent() async {
    final uid = currentUid;
    if (uid != null) await _forget([uid]);
    await continueWithNextAccount();
  }

  /// Permanently deletes the account in use (the caller has already
  /// re-checked the password) and removes it from this device. The caller
  /// then moves on with [continueWithNextAccount].
  static Future<void> deleteCurrentAccount() async {
    final user = Session.auth.currentUser;
    if (user == null) return;
    final uid = user.uid;
    // Delete the profile document while still signed in, then the login.
    await Session.db.collection('users').doc(uid).delete();
    await user.delete();
    await _forget([uid]);
  }
}
