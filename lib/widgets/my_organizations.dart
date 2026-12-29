import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/partners/partner_org_page.dart';
import 'package:rmhconnect/screens/residents/signuporg.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// The charities and organizations the signed-in user belongs to, kept live
/// so an approval shows up straight away.
class MyOrganizations extends StatefulWidget {
  const MyOrganizations({super.key});

  @override
  State<MyOrganizations> createState() => _MyOrganizationsState();
}

class _MyOrganizationsState extends State<MyOrganizations> {
  late final Stream<List<Branch>> _charities = () {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return Stream.value(<Branch>[]);
    return Session.db.collection('users').doc(uid).snapshots().asyncMap((s) async {
      final names = [
        for (final o in (s.data()?['orgs'] as List?) ?? const []) o.toString(),
      ];
      // Charities that were deleted are left out.
      return (await Future.wait(names.map(OrgDirectory.byName)))
          .whereType<Branch>()
          .toList();
    });
  }();
  late final Stream<List<Map<String, dynamic>>> _memberships =
      PartnerOrgService.watchMyMemberships();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Branch>>(
        stream: _charities,
        builder: (context, charities) =>
            StreamBuilder<List<Map<String, dynamic>>>(
          stream: _memberships,
          builder: (context, memberships) {
            if (charities.hasError) {
              return EmptyState(
                  icon: Icons.error_outline,
                  message: 'Could not load your charities: ${charities.error}');
            }
            if (!charities.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            return MyOrganizationsList(
              charities: charities.data!,
              memberships: memberships.data ?? const [],
            );
          },
        ),
      );
}

/// The list itself. [memberships] are the user's `partnerOrgMembers`
/// records; declined requests aren't shown.
class MyOrganizationsList extends StatelessWidget {
  final List<Branch> charities;
  final List<Map<String, dynamic>> memberships;
  const MyOrganizationsList(
      {super.key, required this.charities, required this.memberships});

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
        child: Text(text,
            style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: CharityConnectTheme.secondaryTextColor)),
      );

  @override
  Widget build(BuildContext context) {
    final orgs = [
      for (final m in memberships)
        if (m['status'] != ApplicationStatus.denied) m,
    ];
    if (charities.isEmpty && orgs.isEmpty) {
      return const EmptyState(
          icon: Icons.groups_outlined,
          message: 'You haven\'t joined a charity or organization yet.');
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (charities.isNotEmpty) _heading('Charities'),
        for (final c in charities)
          OrgCard(
            name: c.name,
            photoUrl: c.url,
            description: c.info.isNotEmpty ? c.info : c.location,
            badge: 'Charity',
            actionLabel: 'View charity',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    Signuporg(photor: c.url, namee: c.name, linfo: c.info),
              ),
            ),
          ),
        if (orgs.isNotEmpty) _heading('Organizations'),
        for (final m in orgs)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            child: ListTile(
              leading: const Icon(Icons.groups_2,
                  color: CharityConnectTheme.primaryColor),
              title: Text((m['orgName'] ?? 'Organization').toString()),
              subtitle: Text(switch ((m['status'], m['role'])) {
                (ApplicationStatus.pending, 'leader') =>
                  'Waiting for an admin to approve it',
                (ApplicationStatus.pending, _) =>
                  'Waiting for a leader to approve you',
                (_, 'leader') => 'Leader',
                _ => 'Member',
              }),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) =>
                        PartnerOrgPage(orgId: m['orgId'].toString())),
              ),
            ),
          ),
      ],
    );
  }
}
