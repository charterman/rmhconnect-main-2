import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/screens/admins/admin_view_events.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/screens/admins/volunteer_profile_page.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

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
      length: 2,
      child: Scaffold(
        backgroundColor: CharityConnectTheme.backgroundColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Approvals'),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: 'Event sign-ups'),
              Tab(text: 'Milestones'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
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
