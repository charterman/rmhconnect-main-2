import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/screens/admins/admin_view_events.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/screens/admins/volunteer_profile_page.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/widgets/application_card.dart';

/// Admin inbox: event sign-up requests for the admin's branches, and
/// volunteer milestone alerts.
class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({super.key});

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  late final Future<List<String>> _branches = fetchPostableBranches();
  // Created once so the lists keep one live listener each.
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _pendingRequests =
      VolunteerService.requests
          .where('status', isEqualTo: RequestStatus.pending)
          .snapshots();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _pendingApplications =
      MembershipService.watchPending();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _pendingFollows =
      PartnerOrgService.watchPendingFollows();
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _openAlerts =
      VolunteerService.alerts.where('dismissed', isEqualTo: false).snapshots();

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      _snack(done);
    } on CapacityFullException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        backgroundColor: CharityConnectTheme.backgroundColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Approvals'),
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Volunteers'),
              Tab(text: 'Organizations'),
              Tab(text: 'Event sign-ups'),
              Tab(text: 'Milestones'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _pendingApplicationsTab(),
            _pendingFollowsTab(),
            _pendingShiftRequests(),
            _milestoneAlerts(),
          ],
        ),
      ),
    );
  }

  Widget _error(Object? e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load: $e', textAlign: TextAlign.center),
        ),
      );

  /// Lists pending docs from [stream] for this admin's charities
  /// (`branchName`), oldest first.
  Widget _pendingForMyBranches({
    required Stream<QuerySnapshot<Map<String, dynamic>>> stream,
    required String timeField,
    required Widget empty,
    required Widget Function(QueryDocumentSnapshot<Map<String, dynamic>> doc) card,
  }) {
    return FutureBuilder<List<String>>(
      future: _branches,
      builder: (context, branchSnap) {
        if (!branchSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final branches = branchSnap.data!.toSet();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: stream,
          builder: (context, snap) {
            if (snap.hasError) return _error(snap.error);
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = snap.data!.docs
                .where((d) => branches.contains(d.data()['branchName']))
                .toList()
              ..sort((a, b) => ((a.data()[timeField] as Timestamp?)?.millisecondsSinceEpoch ?? 0)
                  .compareTo((b.data()[timeField] as Timestamp?)?.millisecondsSinceEpoch ?? 0));
            if (docs.isEmpty) return empty;
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [for (final d in docs) card(d)],
            );
          },
        );
      },
    );
  }

  Widget _pendingApplicationsTab() => _pendingForMyBranches(
        stream: _pendingApplications,
        timeField: 'submittedAt',
        empty: const EmptyState(
            icon: Icons.how_to_reg_outlined,
            message: 'No volunteer applications waiting.'),
        card: (doc) {
          final d = doc.data();
          final name = (d['fullName'] ?? 'Volunteer').toString();
          return ApplicationCard(
            data: d,
            heading: 'Applying to ${d['branchName']}',
            onApprove: () => _run(() => MembershipService.approve(doc.id),
                '$name can now see ${d['branchName']}'),
            onDecline: () async {
              final note = await askDeclineReason(context, name);
              if (note == null) return;
              await _run(() => MembershipService.deny(doc.id, note), 'Declined $name');
            },
          );
        },
      );

  Widget _pendingFollowsTab() => _pendingForMyBranches(
        stream: _pendingFollows,
        timeField: 'requestedAt',
        empty: const EmptyState(
            icon: Icons.groups_2_outlined,
            message: 'No organizations waiting to follow your charities.'),
        card: (doc) {
          final d = doc.data();
          final org = (d['orgName'] ?? 'Organization').toString();
          final about = (d['orgDescription'] ?? '').toString();
          final note = (d['note'] ?? '').toString();
          return Card(
            margin: const EdgeInsets.only(bottom: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Wants to follow ${d['branchName']}',
                      style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: CharityConnectTheme.primaryColor)),
                  const SizedBox(height: 6),
                  Text(org, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  Text(
                    '${d['memberCount'] ?? 0} approved members · requested by ${d['requestedByName'] ?? 'a leader'}',
                    style: const TextStyle(fontSize: 12.5, color: CharityConnectTheme.secondaryTextColor),
                  ),
                  if (about.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(about),
                  ),
                  if (note.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('"$note"', style: const TextStyle(fontStyle: FontStyle.italic)),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'If approved, its leaders choose which of your events and announcements their members see. Members sign up for events through the organization, and you still approve each sign-up.',
                    style: TextStyle(fontSize: 12, color: CharityConnectTheme.secondaryTextColor),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final reason = await askDeclineReason(context, org);
                            if (reason == null) return;
                            await _run(() => PartnerOrgService.declineFollow(doc.id, reason),
                                'Declined $org');
                          },
                          icon: const Icon(Icons.close),
                          label: const Text('Decline'),
                          style: OutlinedButton.styleFrom(
                              foregroundColor: CharityConnectTheme.errorColor),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _run(() => PartnerOrgService.approveFollow(doc.id),
                              '$org now follows ${d['branchName']}'),
                          icon: const Icon(Icons.check),
                          label: const Text('Approve'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );

  Widget _pendingShiftRequests() {
    return FutureBuilder<List<String>>(
      future: _branches,
      builder: (context, branchSnap) {
        if (!branchSnap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final branches = branchSnap.data!.toSet();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _pendingRequests,
          builder: (context, snap) {
            if (snap.hasError) return _error(snap.error);
            if (!snap.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final docs = snap.data!.docs
                .where((r) => branches.contains(r.data()['orgName']))
                .toList();
            docs.sort((a, b) {
              final ta = a.data()['eventDateTime'] as Timestamp?;
              final tb = b.data()['eventDateTime'] as Timestamp?;
              return (ta?.millisecondsSinceEpoch ?? 0)
                  .compareTo(tb?.millisecondsSinceEpoch ?? 0);
            });
            if (docs.isEmpty) {
              return const EmptyState(
                  icon: Icons.event_available_outlined,
                  message: 'No event sign-ups waiting.');
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: docs.map((r) {
                final d = r.data();
                final name = (d['name'] as String?) ?? 'Volunteer';
                return RequestCard(
                  requestId: r.id,
                  data: d,
                  showEvent: true,
                  onApprove: () => _run(
                      () => VolunteerService.approveRequest(r.id),
                      'Approved $name for ${d['eventTitle']}'),
                  onDeny: () => _run(() => VolunteerService.denyRequest(r.id),
                      'Declined $name'),
                );
              }).toList(),
            );
          },
        );
      },
    );
  }

  Widget _milestoneAlerts() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _openAlerts,
      builder: (context, snap) {
        if (snap.hasError) return _error(snap.error);
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = [...snap.data!.docs];
        docs.sort((a, b) {
          final ta = a.data()['createdAt'] as Timestamp?;
          final tb = b.data()['createdAt'] as Timestamp?;
          return (tb?.millisecondsSinceEpoch ?? 0)
              .compareTo(ta?.millisecondsSinceEpoch ?? 0);
        });
        if (docs.isEmpty) {
          return const EmptyState(
              icon: Icons.emoji_events_outlined,
              message:
                  'No new milestones. Mark volunteers as attended on an event to track their hours.');
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: docs.map((a) {
            final d = a.data();
            final created = d['createdAt'] as Timestamp?;
            return Card(
              color: Colors.white,
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: ListTile(
                onTap: () =>
                    VolunteerProfilePage.open(context, d['uid'] as String),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFF3E0),
                  child: Icon(Icons.emoji_events,
                      color: CharityConnectTheme.warningColor),
                ),
                title: Text('${d['name'] ?? 'A volunteer'} reached ${d['label']}'),
                subtitle: Text([
                  if ((d['volunteerId'] as String?)?.isNotEmpty == true)
                    d['volunteerId'],
                  if (created != null)
                    DateFormat('MMM d').format(created.toDate()),
                  'Consider a thank-you letter or certificate',
                ].join(' · ')),
                trailing: IconButton(
                  tooltip: 'Dismiss',
                  icon: const Icon(Icons.done),
                  onPressed: () => VolunteerService.dismissAlert(a.id),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
