import 'package:flutter/material.dart';
import 'package:rmhconnect/services/roles.dart';

/// Sends a signed-in user to the right home screen for their role.
///
/// An admin only gets the admin screens if at least one of the branches
/// they admin still exists ([Roles.isAdmin]); otherwise they get the
/// volunteer screens.
Future<void> routeSignedInUser(
    BuildContext context, Map<String, dynamic>? userData) async {
  // Clear the stack so Back can't return to login or a previous profile.
  void go(String route) =>
      Navigator.of(context).pushNamedAndRemoveUntil(route, (_) => false);

  // No profile record at all: nothing to open.
  if (userData == null) return go('/login');

  final rawRole = userData['role'];
  if (Roles.isSuperAdmin(rawRole)) return go('/super_admin_navigation');
  final isAdmin = await Roles.isAdmin(userData);
  if (!context.mounted) return;
  // Admin of an existing branch → admin screens; everyone else, including
  // admins whose branches were all deleted, → volunteer screens.
  go(isAdmin ? '/admin_navigation' : '/navigation_screen');
}
