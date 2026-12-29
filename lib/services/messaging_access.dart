import 'package:rmhconnect/services/roles.dart';

/// Who a user may send a message request to.
///
/// - Volunteers in at least one branch: people who share a branch with them
///   (its members and its admins).
/// - Volunteers in no branch: branch admins only, never super admins.
/// - Admins and super admins: anyone.
///
/// Branches that no longer exist don't count, for either person. Chats that
/// already exist aren't affected, so an admin's reply always gets through.
class MessagingAccess {
  MessagingAccess._();

  /// Most people a volunteer can put in one new group chat, besides
  /// themselves (the database rules check each one).
  static const maxGroupOthers = 8;

  static String _norm(String s) => s.trim().toLowerCase();

  /// Existing branches the user belongs to or admins, normalized.
  static Set<String> branchesOf(
      Map<String, dynamic> user, Iterable<String> existingBranches) {
    final existing = existingBranches.map(_norm).toSet();
    return {
      for (final o in (user['orgs'] as List?) ?? const []) _norm(o.toString()),
      for (final b in Roles.listedAdminBranches(user)) _norm(b),
    }.intersection(existing);
  }

  /// Names of the existing branches the user admins.
  static List<String> adminBranchesOf(
      Map<String, dynamic> user, Iterable<String> existingBranches) {
    final admined = Roles.listedAdminBranches(user).map(_norm).toSet();
    return [
      for (final b in existingBranches)
        if (admined.contains(_norm(b))) b,
    ];
  }

  /// Admins and super admins can message anyone.
  static bool isUnrestricted(
          Map<String, dynamic> user, Iterable<String> existingBranches) =>
      Roles.isSuperAdmin(user['role']) ||
      adminBranchesOf(user, existingBranches).isNotEmpty;

  static bool canMessage({
    required Map<String, dynamic> me,
    required Map<String, dynamic> other,
    required Iterable<String> existingBranches,
  }) {
    if (isUnrestricted(me, existingBranches)) return true;
    final mine = branchesOf(me, existingBranches);
    if (mine.isNotEmpty) {
      return branchesOf(other, existingBranches).any(mine.contains);
    }
    return !Roles.isSuperAdmin(other['role']) &&
        adminBranchesOf(other, existingBranches).isNotEmpty;
  }
}
