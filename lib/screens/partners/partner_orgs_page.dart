import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/partners/partner_forms.dart';
import 'package:rmhconnect/screens/partners/partner_org_page.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// Find an organization to join, see your own, or create one.
class PartnerOrgsPage extends StatefulWidget {
  const PartnerOrgsPage({super.key});

  @override
  State<PartnerOrgsPage> createState() => _PartnerOrgsPageState();
}

class _PartnerOrgsPageState extends State<PartnerOrgsPage> {
  final _search = TextEditingController();
  String _query = '';
  late final Stream<List<PartnerOrg>> _orgs = PartnerOrgService.watchAll();
  late final Stream<List<Map<String, dynamic>>> _mine = PartnerOrgService.watchMyMemberships();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String orgId) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => PartnerOrgPage(orgId: orgId)));

  Future<void> _create() async {
    final id = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => const PartnerJoinPage()));
    if (id != null && mounted) _open(id);
  }

  String _statusLabel(Map<String, dynamic>? m) {
    switch (m?['status']) {
      case ApplicationStatus.approved:
        return m!['role'] == 'leader' ? 'Leader' : 'Member';
      case ApplicationStatus.pending:
        return m!['role'] == 'leader'
            ? 'Waiting for admin approval'
            : 'Request pending';
      case ApplicationStatus.denied:
        return 'Not approved';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: CharityConnectTheme.primaryColor,
        foregroundColor: Colors.white,
        title: const Text('Organizations'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Create'),
      ),
      body: StreamBuilder<List<Map<String, dynamic>>>(
        stream: _mine,
        builder: (context, mineSnap) {
          final mine = {for (final m in mineSnap.data ?? const []) m['orgId'] as String: m};
          return StreamBuilder<List<PartnerOrg>>(
            stream: _orgs,
            builder: (context, snap) {
              if (snap.hasError) {
                return EmptyState(icon: Icons.error_outline, message: 'Error: ${snap.error}');
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final all = snap.data!;
              final yours = all.where((o) => mine.containsKey(o.id)).toList();
              final others = all
                  // Not listed until an admin has approved it.
                  .where((o) => o.approved && !mine.containsKey(o.id))
                  .where((o) =>
                      _query.isEmpty ||
                      o.name.toLowerCase().contains(_query) ||
                      o.description.toLowerCase().contains(_query))
                  .toList();

              Widget tile(PartnerOrg o) {
                final status = _statusLabel(mine[o.id]);
                return Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: CharityConnectTheme.primaryColor.withOpacity(0.12),
                      child: const Icon(Icons.groups_2, color: CharityConnectTheme.primaryColor),
                    ),
                    title: Text(o.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      [if (status.isNotEmpty) status, if (o.description.isNotEmpty) o.description]
                          .join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(o.id),
                  ),
                );
              }

              return ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 6),
                    child: Text(
                      'Volunteering with a school, company, club or faith group? Join its organization to see the events its leaders share and sign up through them.',
                      style: TextStyle(color: CharityConnectTheme.secondaryTextColor, height: 1.4),
                    ),
                  ),
                  if (yours.isNotEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 14, 20, 4),
                      child: Text('Your organizations',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    for (final o in yours) tile(o),
                  ],
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
                    child: AppSearchField(
                      controller: _search,
                      hintText: 'Search organizations...',
                      onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                    ),
                  ),
                  if (others.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No organizations found. You can create one.',
                          textAlign: TextAlign.center),
                    ),
                  for (final o in others) tile(o),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
