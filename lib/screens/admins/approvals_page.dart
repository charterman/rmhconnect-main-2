import 'dart:async';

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

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// A live list of things waiting for an admin.
class _Feed {
  List<_Doc>? docs;
  Object? error;
}

/// Admin inbox, in two tabs.
///
/// People: volunteers applying to the admin's charities, sign-ups for those
/// charities' events, and milestones. Organizations: new organizations
/// (every admin sees and can decide on these), and organizations asking to
/// follow one of the admin's charities.
class ApprovalsPage extends StatefulWidget {
  const ApprovalsPage({super.key});

  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> {
  final _applications = _Feed(), _signUps = _Feed(), _alerts = _Feed();
  final _newOrgs = _Feed(), _follows = _Feed();
  final List<StreamSubscription> _subs = [];

  /// The charities this admin looks after; null while loading.
  Set<String>? _branches;
  Object? _branchError;

  /// Creators of new organizations, loaded once for each request.
  final Map<String, Future<Map<String, dynamic>>> _creators = {};

  int _peopleView = 0;
  int _orgView = 0;

  @override
  void initState() {
    super.initState();
    fetchPostableBranches().then((b) {
      if (mounted) setState(() => _branches = b.toSet());
    }).catchError((Object e) {
      if (mounted) setState(() => _branchError = e);
    });
    void listen(_Feed feed, Stream<QuerySnapshot<Map<String, dynamic>>> stream) =>
        _subs.add(stream.listen((s) {
          if (mounted) setState(() => feed.docs = s.docs);
        }, onError: (Object e) {
          if (mounted) setState(() => feed.error = e);
        }));
    listen(_applications, MembershipService.watchPending());
    listen(
        _signUps,
        VolunteerService.requests
            .where('status', isEqualTo: RequestStatus.pending)
            .snapshots());
    listen(_alerts,
        VolunteerService.alerts.where('dismissed', isEqualTo: false).snapshots());
    listen(_newOrgs, PartnerOrgService.watchPendingOrgs());
    listen(_follows, PartnerOrgService.watchPendingFollows());
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// [feed]'s items, only for this admin's charities when [branchField] is
  /// given; null while loading.
  List<_Doc>? _items(_Feed feed, [String? branchField]) {
    if (branchField == null) return feed.docs;
    final branches = _branches;
    if (branches == null) return null;
    return feed.docs
        ?.where((d) => branches.contains(d.data()[branchField]))
        .toList();
  }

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
    } on StateError catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final applications = _items(_applications, 'branchName');
    final signUps = _items(_signUps, 'orgName');
    final alerts = _items(_alerts);
    final newOrgs = _items(_newOrgs);
    final follows = _items(_follows, 'branchName');
    int n(List? l) => l?.length ?? 0;
    String label(String text, int count) => count == 0 ? text : '$text ($count)';

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: CharityConnectTheme.backgroundColor,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Approvals'),
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(text: label('People', n(applications) + n(signUps))),
              Tab(text: label('Organizations', n(newOrgs) + n(follows))),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _section(
              selected: _peopleView,
              onSelect: (i) => setState(() => _peopleView = i),
              labels: [
                label('Applications', n(applications)),
                label('Event sign-ups', n(signUps)),
                label('Milestones', n(alerts)),
              ],
              views: [
                () => _applicationsList(applications),
                () => _signUpsList(signUps),
                () => _alertsList(alerts),
              ],
            ),
            _section(
              selected: _orgView,
              onSelect: (i) => setState(() => _orgView = i),
              labels: [
                label('New organizations', n(newOrgs)),
                label('Follow requests', n(follows)),
              ],
              views: [
                () => _newOrgsList(newOrgs),
                () => _followsList(follows),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// A row of choices with the chosen list below.
  Widget _section({
    required int selected,
    required ValueChanged<int> onSelect,
    required List<String> labels,
    required List<Widget Function()> views,
  }) =>
      Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Row(
                children: [
                  for (var i = 0; i < labels.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: PillChip(
                        label: labels[i],
                        selected: i == selected,
                        onTap: () => onSelect(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(child: views[selected]()),
        ],
      );

  /// [items] as cards, or why there are none to show.
  Widget _list(_Feed feed, List<_Doc>? items,
      {required Widget empty,
      required Widget Function(_Doc) card,
      bool needsBranches = true}) {
    final error = feed.error ?? (needsBranches ? _branchError : null);
    if (error != null) return _error(error);
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return empty;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [for (final d in items) card(d)],
    );
  }

  /// Sorted by the time in [field].
  static List<_Doc>? _byTime(List<_Doc>? docs, String field,
      {bool newestFirst = false}) {
    int t(_Doc d) => (d.data()[field] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
    return docs == null
        ? null
        : ([...docs]..sort((a, b) =>
            newestFirst ? t(b).compareTo(t(a)) : t(a).compareTo(t(b))));
  }

  Widget _error(Object? e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load: $e', textAlign: TextAlign.center),
        ),
      );

  Widget _newOrgsList(List<_Doc>? items) => _list(
        _newOrgs,
        _byTime(items, 'submittedAt'),
        needsBranches: false, // every admin decides on these
        empty: const EmptyState(
            icon: Icons.groups_2_outlined,
            message: 'No new organizations waiting.'),
        card: (doc) {
          final org = PartnerOrg(doc.id, doc.data());
          return FutureBuilder<Map<String, dynamic>>(
            future: _creators.putIfAbsent(
                '${doc.id}/${doc.data()['submittedAt']}',
                () => PartnerOrgService.creatorOf(org)),
            builder: (context, snap) => ApplicationCard(
              data: snap.data?.isNotEmpty == true
                  ? snap.data!
                  : {
                      'fullName': 'Creator',
                      'email': org.data['contactEmail'],
                      'phone': org.data['contactPhone'],
                    },
              heading: 'New organization: ${org.name}',
              about: org.description,
              onApprove: () => _run(() => PartnerOrgService.approveOrg(org.id),
                  '${org.name} is approved'),
              onDecline: () async {
                final note = await askDeclineReason(context, org.name);
                if (note == null) return;
                await _run(() => PartnerOrgService.declineOrg(org.id, note),
                    'Declined ${org.name}');
              },
            ),
          );
        },
      );

  Widget _applicationsList(List<_Doc>? items) => _list(
        _applications,
        _byTime(items, 'submittedAt'),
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

  Widget _followsList(List<_Doc>? items) => _list(
        _follows,
        _byTime(items, 'requestedAt'),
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

  Widget _signUpsList(List<_Doc>? items) => _list(
        _signUps,
        _byTime(items, 'eventDateTime'),
        empty: const EmptyState(
            icon: Icons.event_available_outlined,
            message: 'No event sign-ups waiting.'),
        card: (r) {
          final d = r.data();
          final name = (d['name'] as String?) ?? 'Volunteer';
          return RequestCard(
            requestId: r.id,
            data: d,
            showEvent: true,
            onApprove: () => _run(() => VolunteerService.approveRequest(r.id),
                'Approved $name for ${d['eventTitle']}'),
            onDeny: () => _run(() => VolunteerService.denyRequest(r.id),
                'Declined $name'),
          );
        },
      );

  Widget _alertsList(List<_Doc>? items) => _list(
        _alerts,
        _byTime(items, 'createdAt', newestFirst: true),
        needsBranches: false,
        empty: const EmptyState(
            icon: Icons.emoji_events_outlined,
            message:
                'No new milestones. Mark volunteers as attended on an event to track their hours.'),
        card: (a) {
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
        },
      );
}
