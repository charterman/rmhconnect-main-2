import 'package:flutter/material.dart';

/// Sends a signed-in user to the right home screen for their role.
void routeSignedInUser(BuildContext context, Map<String, dynamic>? userData) {
  // Clear the stack so Back can't return to login or a previous profile.
  void go(String route) =>
      Navigator.of(context).pushNamedAndRemoveUntil(route, (_) => false);

  // No profile record at all: nothing to open.
  if (userData == null) return go('/login');

  final rawRole = userData['role'];
  // A profile without a role is a regular volunteer.
  if (rawRole == null) return go('/navigation_screen');

  if (rawRole is String) {
    if (rawRole == 'super_admin') return go('/super_admin_navigation');
    if (rawRole == 'admin') return go('/admin_navigation');
    return go('/navigation_screen');
  }
  if (rawRole is Map) {
    final values = rawRole.values.map((v) => v.toString());
    if (values.contains('super_admin')) return go('/super_admin_navigation');
    if (values.contains('admin')) return go('/admin_navigation');
    return go('/navigation_screen');
  }
  go('/navigation_screen');
}
