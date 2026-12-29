import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';

/// A branch (an `organizations/{id}` document).
class Branch {
  final String id;
  final Map<String, dynamic> data;
  const Branch(this.id, this.data);

  String get name => (data['name'] ?? '').toString();
  String get location => (data['location'] ?? '').toString();
  String get url => (data['url'] ?? '').toString();
  String get info => (data['info'] ?? '').toString();

  DocumentReference<Map<String, dynamic>> get ref =>
      Session.db.collection('organizations').doc(id);

  /// True when [query] (already lower-cased and trimmed) is in the branch's
  /// name or location. Empty queries match everything.
  bool matches(String query) =>
      query.isEmpty ||
      name.toLowerCase().contains(query) ||
      location.toLowerCase().contains(query);
}

/// The one place the app turns a branch name into its ID.
///
/// People pick and search branches by name; the code then works with the
/// branch's document ID. The branch list is fetched once per profile and
/// refetched when a name isn't found (a branch was just added) or after
/// [invalidate].
class OrgDirectory {
  OrgDirectory._();

  static final Map<String, Future<List<Branch>>> _cache = {}; // by app name

  static String _norm(String s) => s.trim().toLowerCase();

  /// Every branch, sorted by name.
  static Future<List<Branch>> all({bool refresh = false}) {
    final key = Session.app.name;
    if (refresh) _cache.remove(key);
    return _cache.putIfAbsent(key, () async {
      try {
        final snap = await Session.db.collection('organizations').get();
        return snap.docs.map((d) => Branch(d.id, d.data())).toList()
          ..sort((a, b) => _norm(a.name).compareTo(_norm(b.name)));
      } catch (e) {
        _cache.remove(key); // don't keep a failed load
        rethrow;
      }
    });
  }

  /// Forget the cached list (after a branch is added or deleted).
  static void invalidate() => _cache.remove(Session.app.name);

  static Branch? _find(List<Branch> list, String name) {
    for (final b in list) {
      if (b.name == name) return b;
    }
    final n = _norm(name);
    for (final b in list) {
      if (_norm(b.name) == n) return b;
    }
    return null;
  }

  /// The branch called [name] (exact match first, then ignoring case and
  /// surrounding spaces), or null.
  static Future<Branch?> byName(String name) async {
    if (name.trim().isEmpty) return null;
    return _find(await all(), name) ?? _find(await all(refresh: true), name);
  }

  static Future<String?> idForName(String name) async =>
      (await byName(name))?.id;

  /// The branch with document [id], read fresh.
  static Future<Branch?> byId(String id) async {
    final snap = await Session.db.collection('organizations').doc(id).get();
    final data = snap.data();
    return data == null ? null : Branch(snap.id, data);
  }

  /// Live updates of the branch called [name]; emits null if none.
  static Stream<Branch?> watchByName(String name) =>
      Stream.fromFuture(byName(name)).asyncExpand((b) => b == null
          ? Stream<Branch?>.value(null)
          : b.ref.snapshots().map((s) =>
              s.data() == null ? null : Branch(s.id, s.data()!)));

  /// Whether another branch already uses [name] (ignoring case and spaces).
  static Future<bool> nameTaken(String name) async =>
      _find(await all(refresh: true), name) != null;

  /// Adds a branch. Throws [StateError] if the name is already used.
  static Future<String> create(String name, String location) async {
    final clean = name.trim();
    if (clean.isEmpty) throw StateError('Enter a branch name.');
    if (await nameTaken(clean)) {
      throw StateError('A branch called "$clean" already exists.');
    }
    final ref = await Session.db.collection('organizations').add({
      'name': clean,
      'location': location.trim(),
    });
    invalidate();
    return ref.id;
  }

  /// Deletes the one branch with document [id].
  static Future<void> delete(String id) async {
    await Session.db.collection('organizations').doc(id).delete();
    invalidate();
  }
}
