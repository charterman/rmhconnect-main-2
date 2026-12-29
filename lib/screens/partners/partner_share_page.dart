import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// Leaders choose which of a followed charity's upcoming events and recent
/// announcements their organization's members can see. Members only ever
/// see what's switched on here.
class PartnerSharePage extends StatefulWidget {
  final PartnerOrg org;
  final String branchId;
  final String branchName;
  const PartnerSharePage({
    super.key,
    required this.org,
    required this.branchId,
    required this.branchName,
  });

  @override
  State<PartnerSharePage> createState() => _PartnerSharePageState();
}

class _PartnerSharePageState extends State<PartnerSharePage> {
  late final Stream<List<Map<String, dynamic>>> _events =
      PartnerOrgService.watchCharityContent(widget.branchId, 'activities');
  late final Stream<List<Map<String, dynamic>>> _announcements =
      PartnerOrgService.watchCharityContent(widget.branchId, 'announcements');

  bool _isShared(Map<String, dynamic> item) =>
      List<String>.from(item['sharedWithOrgs'] ?? const []).contains(widget.org.id);

  Future<void> _set(Map<String, dynamic> item, bool on) async {
    try {
      await PartnerOrgService.setShared(item['path'] as String, widget.org.id, on);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not update sharing: $e')));
    }
  }

  Future<void> _setAll(List<Map<String, dynamic>> items, bool on) async {
    for (final i in items.where((i) => _isShared(i) != on)) {
      await _set(i, on);
    }
  }

  Widget _list({
    required Stream<List<Map<String, dynamic>>> stream,
    required String empty,
    required String Function(Map<String, dynamic>) title,
    required String Function(Map<String, dynamic>) subtitle,
  }) =>
      StreamBuilder<List<Map<String, dynamic>>>(
        stream: stream,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyState(icon: Icons.error_outline, message: 'Could not load: ${snap.error}');
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final items = snap.data!;
          if (items.isEmpty) return EmptyState(icon: Icons.inbox_outlined, message: empty);
          final shared = items.where(_isShared).length;
          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('$shared of ${items.length} shared with members',
                          style: const TextStyle(color: CharityConnectTheme.secondaryTextColor)),
                    ),
                    TextButton(
                      onPressed: () => _setAll(items, shared < items.length),
                      child: Text(shared < items.length ? 'Share all' : 'Hide all'),
                    ),
                  ],
                ),
              ),
              for (final i in items)
                SwitchListTile(
                  value: _isShared(i),
                  onChanged: (v) => _set(i, v),
                  title: Text(title(i), maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(subtitle(i), maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
          );
        },
      );

  String _when(Object? ts) {
    final d = (ts as Timestamp?)?.toDate();
    return d == null ? '' : DateFormat('EEE, MMM d · h:mm a').format(d);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: CharityConnectTheme.backgroundColor,
        appBar: AppBar(
          backgroundColor: CharityConnectTheme.primaryColor,
          foregroundColor: Colors.white,
          title: Text('Share from ${widget.branchName}'),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [Tab(text: 'Upcoming events'), Tab(text: 'Announcements')],
          ),
        ),
        body: Column(
          children: [
            Container(
              width: double.infinity,
              color: CharityConnectTheme.primaryColor.withOpacity(0.06),
              padding: const EdgeInsets.all(12),
              child: Text(
                'Members of ${widget.org.name} only see what you switch on. They sign up for events through ${widget.org.name}, and ${widget.branchName} still approves each sign-up.',
                style: const TextStyle(fontSize: 12.5, height: 1.35),
              ),
            ),
            Expanded(
              child: TabBarView(children: [
                _list(
                  stream: _events,
                  empty: 'No upcoming events.',
                  title: (i) => (i['title'] ?? 'Event').toString(),
                  subtitle: (i) => _when(i['dateTime']),
                ),
                _list(
                  stream: _announcements,
                  empty: 'No announcements.',
                  title: (i) => (i['description'] ?? '').toString(),
                  subtitle: (i) => [_when(i['timestamp']), 'by ${i['postedBy'] ?? 'staff'}']
                      .where((s) => s.isNotEmpty)
                      .join(' · '),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
