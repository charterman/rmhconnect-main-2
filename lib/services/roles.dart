import 'package:rmhconnect/services/org_directory.dart';

/// Works out what a user can do from `users/{uid}.role`, ignoring branches
/// that no longer exist.
///
/// `role` is either a String (`'super_admin'`, or a legacy `'admin'` of the
/// branch named in `location`) or a map of branch name → role
/// (`{'Family House – Downtown': 'admin'}`). An admin role for a deleted
/// branch gives no admin rights or badge. Super admin isn't tied to a
/// branch, so it always counts.
class Roles {
  Roles._();

  static bool isSuperAdmin(dynamic role) =>
      role == 'super_admin' ||
      (role is Map && role.values.any((v) => v.toString() == 'super_admin'));

  /// Branch names the user is listed as admin of, whether or not they exist.
  static List<String> listedAdminBranches(Map<String, dynamic>? userData) {
    final role = userData?['role'];
    if (role == 'admin') {
      final loc = (userData?['location'] ?? '').toString().trim();
      return loc.isEmpty ? [] : [loc];
    }
    if (role is Map) {
      return [
        for (final e in role.entries)
          if (e.value.toString().toLowerCase() == 'admin') e.key.toString(),
      ];
    }
    return [];
  }

  /// For each of [names] that is an existing branch, that branch's current
  /// name (matching ignores case and surrounding spaces). If the branch list
  /// can't be loaded, every name is kept as it is, so nobody loses access
  /// just for being offline.
  static Future<Map<String, String>> _existingByName(Iterable<String> names) async {
    final wanted = names.toSet().toList();
    if (wanted.isEmpty) return {};
    try {
      var branches = await OrgDirectory.all();
      String? match(String n) {
        final t = n.trim().toLowerCase();
        for (final b in branches) {
          if (b.name == n || b.name.trim().toLowerCase() == t) return b.name;
        }
        return null;
      }

      // A name we don't know might be a branch added since the list was
      // loaded: look once more before treating it as deleted.
      if (wanted.any((n) => match(n) == null)) {
        branches = await OrgDirectory.all(refresh: true);
      }
      final out = <String, String>{};
      for (final n in wanted) {
        final m = match(n);
        if (m != null) out[n] = m;
      }
      return out;
    } catch (_) {
      return {for (final n in wanted) n: n};
    }
  }

  /// The current names of the existing branches among [names].
  static Future<List<String>> existing(Iterable<String> names) async =>
      (await _existingByName(names)).values.toSet().toList();

  /// Existing branches the user is listed as admin of (sorted). Super admins
  /// can act on every branch whatever this returns.
  static Future<List<String>> adminBranches(
          Map<String, dynamic>? userData) async =>
      (await existing(listedAdminBranches(userData)))..sort();

  /// True for a super admin, or an admin of at least one existing branch.
  static Future<bool> isAdmin(Map<String, dynamic>? userData) async =>
      isSuperAdmin(userData?['role']) ||
      (await adminBranches(userData)).isNotEmpty;

  /// The user's `role` with entries for deleted branches removed, for
  /// showing on a profile. A legacy `'admin'` whose branch is gone becomes
  /// `'user'`.
  static Future<dynamic> withoutDeletedBranches(
      Map<String, dynamic>? userData) async {
    final role = userData?['role'];
    if (role == 'admin') {
      return (await adminBranches(userData)).isEmpty ? 'user' : role;
    }
    if (role is Map) {
      final map = Map<String, dynamic>.from(role);
      final keep = await _existingByName(map.keys);
      final out = <String, dynamic>{};
      map.forEach((k, v) {
        // Keep super admin even without a branch; drop deleted branches.
        if (v.toString() == 'super_admin' || keep.containsKey(k)) out[k] = v;
      });
      return out;
    }
    return role;
  }
}
