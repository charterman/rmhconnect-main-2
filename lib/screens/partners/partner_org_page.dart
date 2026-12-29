import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/partners/partner_forms.dart';
import 'package:rmhconnect/screens/partners/partner_share_page.dart';
import 'package:rmhconnect/services/live_events.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/partner_org_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/widgets/application_card.dart';

/// An organization's page. Anyone can ask to join; members see the
/// charities it follows; leaders also review join requests, manage members,
/// follow charities and choose what to share.
class PartnerOrgPage extends StatefulWidget {
  final String orgId;
  const PartnerOrgPage({super.key, required this.orgId});

  @override
  State<PartnerOrgPage> createState() => _PartnerOrgPageState();
}

class _PartnerOrgPageState extends State<PartnerOrgPage> {
  late final Stream<PartnerOrg?> _org = shareReplay(PartnerOrgService.watch(widget.orgId));
  late final Stream<Map<String, dynamic>?> _mine =
      shareReplay(PartnerOrgService.watchMine(widget.orgId));
  late final Stream<List<Map<String, dynamic>>> _members =
      shareReplay(PartnerOrgService.watchMembers(widget.orgId));
  late final Stream<List<Map<String, dynamic>>> _follows =
      shareReplay(PartnerOrgService.watchFollowsOf(widget.orgId));

  String? get _uid => Session.auth.currentUser?.uid;

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      _snack(done);
    } on StateError catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Something went wrong: $e');
    }
  }

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
          ],
        ),
      ) ==
      true;

  Future<void> _join(PartnerOrg org) async {
    final sent = await Navigator.push<String>(
        context, MaterialPageRoute(builder: (_) => PartnerJoinPage(org: org)));
    if (sent != null) _snack('Request sent to ${org.name}\'s leaders');
  }

  /// Changes a declined organization and sends it to the admins again.
  Future<void> _sendAgain(PartnerOrg org) async {
    final name = TextEditingController(text: org.name);
    final about = TextEditingController(text: org.description);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send for approval again'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Organization name'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: about,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'About the organization'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send')),
        ],
      ),
    );
    final newName = name.text, newAbout = about.text;
    if (ok != true) return;
    if (newName.trim().isEmpty || newAbout.trim().isEmpty) {
      return _snack('Give it a name and a short description.');
    }
    await _run(() => PartnerOrgService.resubmit(org, newName, newAbout),
        'Sent to the admins');
  }

  Future<void> _withdraw(PartnerOrg org) async {
    if (!await _confirm('Withdraw ${org.name}?',
        'The request to create it is deleted. You can start a new one any time.',
        'Withdraw')) {
      return;
    }
    final page = Navigator.of(context);
    try {
      await PartnerOrgService.withdraw(org);
      if (page.mounted) page.pop();
    } catch (_) {
      _snack('Couldn\'t withdraw it. Try again.');
    }
  }

  /// What people see while an organization isn't approved: its creator gets
  /// the admins' answer, everyone else just that it isn't open.
  Widget _notApproved(PartnerOrg org) {
    final declined = org.status == ApplicationStatus.denied;
    if (org.data['createdBy'] != _uid) {
      return const EmptyState(
          icon: Icons.hourglass_empty,
          message: 'This organization isn\'t open yet. An admin has to approve it first.');
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(org.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Text(org.description, style: const TextStyle(height: 1.4)),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: (declined ? CharityConnectTheme.errorColor : CharityConnectTheme.warningColor)
                .withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            declined
                ? 'An admin didn\'t approve this organization'
                    '${org.decisionNote.isEmpty ? '.' : ': "${org.decisionNote}"'}'
                : 'Waiting for an admin to approve this organization. After that you can let people join and ask charities to let you follow them.',
            style: const TextStyle(height: 1.35),
          ),
        ),
        const SizedBox(height: 18),
        if (declined) ...[
          ElevatedButton.icon(
            onPressed: () => _sendAgain(org),
            icon: const Icon(Icons.send),
            label: const Text('Change it and send again'),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton(
          onPressed: () => _withdraw(org),
          style: OutlinedButton.styleFrom(foregroundColor: CharityConnectTheme.errorColor),
          child: const Text('Withdraw request'),
        ),
      ],
    );
  }

  Future<void> _leave(PartnerOrg org) async {
    if (!await _confirm('Leave ${org.name}?',
        'You\'ll stop seeing the events and announcements it shares. To come back you\'ll need to ask again.',
        'Leave')) {
      return;
    }
    final uid = _uid;
    if (uid == null) return;
    await _run(() => PartnerOrgService.removeMember(org.id, uid), 'You left ${org.name}');
  }

  Future<void> _followCharity(PartnerOrg org, Set<String> alreadyFollowing) async {
    final branches = (await OrgDirectory.all(refresh: true))
        .where((b) => !alreadyFollowing.contains(b.id))
        .toList();
    if (!mounted) return;
    if (branches.isEmpty) return _snack('Your organization already follows every charity.');
    Branch? picked;
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Follow a charity'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('The charity\'s staff will review your request.',
                    style: TextStyle(color: CharityConnectTheme.secondaryTextColor)),
                const SizedBox(height: 12),
                DropdownButtonFormField<Branch>(
                  isExpanded: true,
                  value: picked,
                  decoration: const InputDecoration(
                      labelText: 'Charity', border: OutlineInputBorder()),
                  items: [
                    for (final b in branches)
                      DropdownMenuItem(value: b, child: Text(b.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (b) => setLocal(() => picked = b),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Message to the charity (optional)',
                    hintText: 'Who you are and how you\'d like to help',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            ElevatedButton(
              onPressed: picked == null ? null : () => Navigator.pop(context, true),
              child: const Text('Send request'),
            ),
          ],
        ),
      ),
    );
    final text = note.text;
    note.dispose();
    if (ok != true || picked == null) return;
    await _run(() => PartnerOrgService.requestFollow(org, picked!, text),
        'Request sent to ${picked!.name}');
  }

  // ── Tabs ──────────────────────────────────────────────────────────────────

  Widget _about(PartnerOrg org, Map<String, dynamic>? mine) {
    final status = mine?['status'] as String?;
    final member = status == ApplicationStatus.approved;
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _follows,
      builder: (context, snap) {
        final following = (snap.data ?? const [])
            .where((f) => f['status'] == ApplicationStatus.approved)
            .toList();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(org.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            if (org.description.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(org.description, style: const TextStyle(height: 1.4)),
              ),
            const SizedBox(height: 18),
            if (member)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  org.isLeader(_uid)
                      ? 'You\'re a leader of this organization.'
                      : 'You\'re a member. Events and announcements it shares appear on your Home screen.',
                ),
              )
            else if (status == ApplicationStatus.pending)
              const Text('Your request to join is waiting for a leader to review it.',
                  style: TextStyle(color: CharityConnectTheme.secondaryTextColor))
            else ...[
              if (status == ApplicationStatus.denied)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    'Your last request wasn\'t approved'
                    '${(mine?['decisionNote'] ?? '').toString().isNotEmpty ? ': "${mine!['decisionNote']}"' : '.'}',
                    style: const TextStyle(color: CharityConnectTheme.errorColor),
                  ),
                ),
              SizedBox(
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: () => _join(org),
                  icon: const Icon(Icons.group_add_outlined),
                  label: Text(status == ApplicationStatus.denied ? 'Ask again' : 'Request to join'),
                ),
              ),
            ],
            const SizedBox(height: 24),
            const Text('Volunteers with', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (following.isEmpty)
              const Text('No charities yet.',
                  style: TextStyle(color: CharityConnectTheme.secondaryTextColor)),
            for (final f in following)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.home_work_outlined, color: CharityConnectTheme.primaryColor),
                title: Text((f['branchName'] ?? '').toString()),
              ),
            if (member) ...[
              const SizedBox(height: 24),
              OutlinedButton.icon(
                onPressed: () => _leave(org),
                icon: const Icon(Icons.logout),
                label: const Text('Leave organization'),
                style: OutlinedButton.styleFrom(foregroundColor: CharityConnectTheme.errorColor),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _requests(PartnerOrg org) => StreamBuilder<List<Map<String, dynamic>>>(
        stream: _members,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final pending =
              snap.data!.where((m) => m['status'] == ApplicationStatus.pending).toList();
          if (pending.isEmpty) {
            return const EmptyState(
                icon: Icons.how_to_reg_outlined, message: 'No requests to join right now.');
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final m in pending)
                ApplicationCard(
                  data: m,
                  onApprove: () => _run(() => PartnerOrgService.approveMember(m['docId']),
                      '${m['fullName']} joined ${org.name}'),
                  onDecline: () async {
                    final note = await askDeclineReason(context, (m['fullName'] ?? '').toString());
                    if (note == null) return;
                    await _run(() => PartnerOrgService.declineMember(m['docId'], note),
                        'Declined ${m['fullName']}');
                  },
                ),
            ],
          );
        },
      );

  Widget _memberList(PartnerOrg org) => StreamBuilder<List<Map<String, dynamic>>>(
        stream: _members,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final people =
              snap.data!.where((m) => m['status'] == ApplicationStatus.approved).toList()
                ..sort((a, b) {
                  final la = org.isLeader(a['uid']) ? 0 : 1, lb = org.isLeader(b['uid']) ? 0 : 1;
                  return la.compareTo(lb);
                });
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final m in people)
                ListTile(
                  leading: VerificationPhoto(data: m, radius: 22),
                  title: Text((m['fullName'] ?? 'Member').toString()),
                  subtitle: Text([
                    if (org.isLeader(m['uid'])) 'Leader',
                    if ((m['phone'] ?? '').toString().isNotEmpty) m['phone'],
                    if ((m['email'] ?? '').toString().isNotEmpty) m['email'],
                  ].join(' · ')),
                  trailing: m['uid'] == _uid
                      ? null
                      : PopupMenuButton<String>(
                          onSelected: (v) async {
                            final name = (m['fullName'] ?? 'this person').toString();
                            if (v == 'lead') {
                              await _run(() => PartnerOrgService.setLeader(org.id, m['uid'], true),
                                  '$name is now a leader');
                            } else if (v == 'unlead') {
                              await _run(() => PartnerOrgService.setLeader(org.id, m['uid'], false),
                                  '$name is no longer a leader');
                            } else if (v == 'remove' &&
                                await _confirm('Remove $name?',
                                    'They\'ll stop seeing what ${org.name} shares.', 'Remove')) {
                              await _run(() => PartnerOrgService.removeMember(org.id, m['uid']),
                                  'Removed $name');
                            }
                          },
                          itemBuilder: (context) => [
                            org.isLeader(m['uid'])
                                ? const PopupMenuItem(value: 'unlead', child: Text('Remove as leader'))
                                : const PopupMenuItem(value: 'lead', child: Text('Make a leader')),
                            const PopupMenuItem(value: 'remove', child: Text('Remove from organization')),
                          ],
                        ),
                ),
            ],
          );
        },
      );

  Widget _charities(PartnerOrg org) => StreamBuilder<List<Map<String, dynamic>>>(
        stream: _follows,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final follows = snap.data!;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Follow a charity to volunteer with it as a group. Once its staff approve, choose which of its events and announcements your members can see.',
                style: TextStyle(color: CharityConnectTheme.secondaryTextColor, height: 1.4),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => _followCharity(org, {for (final f in follows) f['branchId'] as String}),
                icon: const Icon(Icons.add),
                label: const Text('Follow a charity'),
              ),
              const SizedBox(height: 12),
              for (final f in follows)
                Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text((f['branchName'] ?? '').toString(),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(
                          switch (f['status']) {
                            ApplicationStatus.approved => 'Approved',
                            ApplicationStatus.pending => 'Waiting for the charity to approve',
                            _ => 'Not approved'
                                '${(f['decisionNote'] ?? '').toString().isNotEmpty ? ': "${f['decisionNote']}"' : ''}',
                          },
                          style: TextStyle(
                            color: f['status'] == ApplicationStatus.approved
                                ? Colors.green.shade700
                                : f['status'] == ApplicationStatus.pending
                                    ? CharityConnectTheme.secondaryTextColor
                                    : CharityConnectTheme.errorColor,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (f['status'] == ApplicationStatus.approved)
                              ElevatedButton.icon(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => PartnerSharePage(
                                      org: org,
                                      branchId: f['branchId'],
                                      branchName: (f['branchName'] ?? '').toString(),
                                    ),
                                  ),
                                ),
                                icon: const Icon(Icons.visibility_outlined),
                                label: const Text('Choose what to share'),
                              ),
                            TextButton(
                              onPressed: () async {
                                if (await _confirm('Stop following ${f['branchName']}?',
                                    'Members will stop seeing what you shared from it.', 'Stop following')) {
                                  await _run(() => PartnerOrgService.unfollow(f['docId']), 'Stopped following');
                                }
                              },
                              child: Text(f['status'] == ApplicationStatus.pending
                                  ? 'Cancel request'
                                  : 'Stop following'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PartnerOrg?>(
      stream: _org,
      builder: (context, orgSnap) {
        if (orgSnap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final org = orgSnap.data;
        if (org == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.groups_2_outlined, message: 'This organization no longer exists.'),
          );
        }
        return StreamBuilder<Map<String, dynamic>?>(
          stream: _mine,
          builder: (context, mineSnap) {
            final mine = mineSnap.data;
            final leader = org.approved && org.isLeader(_uid) && mine?['status'] == ApplicationStatus.approved;
            final appBar = AppBar(
              backgroundColor: CharityConnectTheme.primaryColor,
              foregroundColor: Colors.white,
              title: Text(org.name),
              bottom: leader
                  ? const TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelColor: Colors.white,
                      unselectedLabelColor: Colors.white70,
                      indicatorColor: Colors.white,
                      tabs: [
                        Tab(text: 'About'),
                        Tab(text: 'Requests'),
                        Tab(text: 'Members'),
                        Tab(text: 'Charities'),
                      ],
                    )
                  : null,
            );
            if (!leader) {
              return Scaffold(
                backgroundColor: CharityConnectTheme.backgroundColor,
                appBar: appBar,
                body: org.approved ? _about(org, mine) : _notApproved(org),
              );
            }
            return DefaultTabController(
              length: 4,
              child: Scaffold(
                backgroundColor: CharityConnectTheme.backgroundColor,
                appBar: appBar,
                body: TabBarView(children: [
                  _about(org, mine),
                  _requests(org),
                  _memberList(org),
                  _charities(org),
                ]),
              ),
            );
          },
        );
      },
    );
  }
}
