import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/admins/volunteer_profile_page.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';

/// Admin view of one event: capacity, hosts, pending sign-up requests to
/// approve or deny, and approved participants (with attendance → hours).
///
/// An event posted to several branches is stored once per branch; this page
/// gathers every copy in the branches the viewer can manage (all branches for
/// a super admin), so there is no branch to pick.
class AdminViewEvents extends StatefulWidget {
  /// The organization's *name* (kept as `orgid` for the existing route).
  final dynamic orgid;
  final dynamic eventid;
  const AdminViewEvents({
    super.key,
    required this.orgid,
    required this.eventid,
  });

  @override
  State<AdminViewEvents> createState() => _AdminViewEventsState();
}

typedef _Copy = ({String orgId, String orgName, String eventId});

class _AdminViewEventsState extends State<AdminViewEvents> {
  String get _eventId => widget.eventid as String;

  bool _loading = true;
  String? _error;
  List<_Copy> _copies = [];
  final Map<String, Map<String, dynamic>> _eventByCopy = {}; // by event id
  final Map<String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _participantsByCopy = {};
  Stream<QuerySnapshot<Map<String, dynamic>>>? _requestsStream;
  final List<StreamSubscription> _subs = [];

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// Finds the event's copies the viewer can manage and listens to each
  /// one's details and participants.
  Future<void> _start() async {
    try {
      final orgId = await VolunteerService.orgIdForName(widget.orgid as String);
      if (orgId == null) {
        setState(() {
          _error = 'Organization not found';
          _loading = false;
        });
        return;
      }
      final all = await VolunteerService.copiesOf(orgId, _eventId);
      final visible = (await fetchPostableBranches()).toSet();
      final copies = [
        all.first, // the one that was opened
        ...all.skip(1).where((c) => visible.contains(c.orgName)),
      ];
      if (!mounted) return;
      setState(() {
        _copies = copies;
        _requestsStream =
            VolunteerService.requests
                .where(
                  'eventId',
                  whereIn: copies.map((c) => c.eventId).toList(),
                )
                .where('status', isEqualTo: RequestStatus.pending)
                .snapshots();
      });
      for (final c in copies) {
        final ref = VolunteerService.eventRef(c.orgId, c.eventId);
        _subs.add(
          ref.snapshots().listen((snap) {
            if (!mounted) return;
            setState(() => _eventByCopy[c.eventId] = snap.data() ?? {});
          }),
        );
        _subs.add(
          ref.collection('participants').snapshots().listen((snap) {
            if (!mounted) return;
            setState(() {
              _participantsByCopy[c.eventId] = snap.docs;
              _loading =
                  !_copies.every(
                    (x) => _participantsByCopy.containsKey(x.eventId),
                  );
            });
          }),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Could not load event: $e';
          _loading = false;
        });
      }
    }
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
    } catch (e) {
      _snack('Error: $e');
    }
  }

  Future<void> _markAttended(
    _Copy copy,
    String uid,
    String name,
    Map<String, dynamic> event,
  ) async {
    final hours = (event['durationHours'] as num?) ?? 0;
    try {
      final reached = await VolunteerService.recordAttendance(
        orgId: copy.orgId,
        eventId: copy.eventId,
        uid: uid,
        hours: hours,
        eventTitle: event['title'] ?? 'Event',
      );
      _snack(
        reached.isEmpty
            ? 'Recorded $hours hours for $name'
            : '$name reached a milestone: ${reached.join(', ')}',
      );
    } catch (e) {
      _snack('Error: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(title: const Text('Event Sign-ups')),
      body:
          _error != null
              ? Center(child: Text(_error!))
              : _copies.isEmpty || _loading
              ? const Center(child: CircularProgressIndicator())
              : _buildBody(),
    );
  }

  Widget _buildBody() {
    final multi = _copies.length > 1;
    final event = _eventByCopy[_copies.first.eventId] ?? {};
    // Hosts from every branch's copy.
    final hosts = <String, dynamic>{
      for (final c in _copies)
        ...Map<String, dynamic>.from(
          (_eventByCopy[c.eventId]?['hosts'] as Map?) ?? {},
        ),
    };
    final summaryEvent = {...event, 'hosts': hosts};
    var filled = 0;
    var cap = 0;
    final branchLines = <String>[];
    for (final c in _copies) {
      final n = _participantsByCopy[c.eventId]?.length ?? 0;
      final cCap = VolunteerService.capacityOf(_eventByCopy[c.eventId]);
      filled += n;
      cap += cCap;
      branchLines.add(cCap > 0 ? '${c.orgName} $n/$cCap' : '${c.orgName} $n');
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _EventSummary(
          event: {...event, 'capacity': cap},
          filled: filled,
          branches: multi ? branchLines.join('  ·  ') : null,
        ),
        const SizedBox(height: 20),
        _HostsSection(
          event: summaryEvent,
          onToggle:
              (hosting) => _run(
                () => VolunteerService.setHostingEverywhere(
                  _copies.first.orgId,
                  _copies.first.eventId,
                  hosting,
                ),
                hosting
                    ? 'You are hosting this event in every branch'
                    : 'You are no longer hosting this event',
              ),
        ),
        const SizedBox(height: 20),
        if (_requestsStream != null)
          _PendingRequests(
            stream: _requestsStream!,
            showBranch: multi,
            onApprove:
                (id, name) => _run(
                  () => VolunteerService.approveRequest(id),
                  'Approved $name',
                ),
            onDeny:
                (id, name) => _run(
                  () => VolunteerService.denyRequest(id),
                  'Declined $name',
                ),
          ),
        const SizedBox(height: 20),
        Text(
          'Approved ($filled)',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (filled == 0)
          const Text(
            'No one is approved yet.',
            style: TextStyle(color: CharityConnectTheme.secondaryTextColor),
          ),
        for (final c in _copies)
          for (final p in _participantsByCopy[c.eventId] ?? const [])
            _participantCard(c, p, multi),
      ],
    );
  }

  Widget _participantCard(
    _Copy copy,
    QueryDocumentSnapshot<Map<String, dynamic>> p,
    bool showBranch,
  ) {
    final d = p.data();
    final name = (d['name'] as String?) ?? 'Volunteer';
    final attended = d['attended'] == true;
    final detail = _groupLabel(d) ?? (d['userEmail'] as String? ?? '');
    final event = _eventByCopy[copy.eventId] ?? {};
    return _PersonCard(
      uid: p.id,
      name: name,
      pfp: d['pfp'] as String?,
      volunteerId: (d['volunteerId'] as String?) ?? '',
      subtitle:
          showBranch
              ? [copy.orgName, if (detail.isNotEmpty) detail].join(' · ')
              : detail,
      trailing:
          attended
              ? const Chip(
                avatar: Icon(Icons.check, size: 16),
                label: Text('Attended'),
              )
              : PopupMenuButton<String>(
                onSelected: (v) {
                  if (v == 'attended') {
                    _markAttended(copy, p.id, name, event);
                  } else if (v == 'remove') {
                    _run(
                      () => VolunteerService.removeParticipant(
                        copy.orgId,
                        copy.eventId,
                        p.id,
                      ),
                      'Removed $name',
                    );
                  }
                },
                itemBuilder:
                    (_) => const [
                      PopupMenuItem(
                        value: 'attended',
                        child: Text('Mark attended'),
                      ),
                      PopupMenuItem(
                        value: 'remove',
                        child: Text('Remove from event'),
                      ),
                    ],
              ),
    );
  }
}

String? _groupLabel(Map<String, dynamic> d) {
  final g = d['groupName'] as String?;
  if (g == null || g.isEmpty) return null;
  return '$g · ${d['groupSize'] ?? '?'} people';
}

class _EventSummary extends StatelessWidget {
  final Map<String, dynamic> event;
  final int filled;

  /// Per-branch counts when the event is in several branches.
  final String? branches;
  const _EventSummary({
    required this.event,
    required this.filled,
    this.branches,
  });

  @override
  Widget build(BuildContext context) {
    final type = EventType.of(event);
    final cap = VolunteerService.capacityOf(event);
    final hours = event['durationHours'] as num?;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: CharityConnectTheme.primaryColor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            event['title'] ?? 'Event',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            [
              EventType.label(type),
              cap > 0
                  ? '$filled / $cap ${EventType.spotNoun(type, cap)}'
                  : '$filled ${EventType.spotNoun(type, filled)} · no limit',
              if (hours != null && hours > 0) '$hours h',
            ].join('  ·  '),
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
          if (branches != null) ...[
            const SizedBox(height: 4),
            Text(
              branches!,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
          if (cap > 0) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (filled / cap).clamp(0, 1).toDouble(),
                minHeight: 6,
                backgroundColor: Colors.white24,
                color:
                    filled >= cap
                        ? CharityConnectTheme.warningColor
                        : Colors.white,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Admins / super admins hosting (chairing, guiding) the event. They are
/// shown to volunteers and don't take volunteer spots.
class _HostsSection extends StatelessWidget {
  final Map<String, dynamic> event;
  final void Function(bool hosting) onToggle;
  const _HostsSection({required this.event, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final hosts = VolunteerService.hostsOf(event);
    final hosting = VolunteerService.isHost(event);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Hosts (${hosts.length})',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => onToggle(!hosting),
              icon: Icon(hosting ? Icons.star : Icons.star_outline, size: 18),
              label: Text(hosting ? 'Stop hosting' : 'Host this event'),
            ),
          ],
        ),
        if (hosts.isEmpty)
          const Text(
            'No admins are hosting yet. Hosts are shown to volunteers.',
            style: TextStyle(color: CharityConnectTheme.secondaryTextColor),
          )
        else
          ...hosts.map(
            (h) => ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: const Icon(
                Icons.star,
                color: CharityConnectTheme.primaryColor,
              ),
              title: Text(h.name),
              subtitle: Text(VolunteerService.hostRoleLabel(h.role)),
            ),
          ),
      ],
    );
  }
}

class _PendingRequests extends StatelessWidget {
  final Stream<QuerySnapshot<Map<String, dynamic>>> stream;
  final bool showBranch;
  final void Function(String requestId, String name) onApprove;
  final void Function(String requestId, String name) onDeny;
  const _PendingRequests({
    required this.stream,
    this.showBranch = false,
    required this.onApprove,
    required this.onDeny,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        final docs = [...?snap.data?.docs];
        docs.sort((a, b) {
          final ta = a.data()['requestedAt'] as Timestamp?;
          final tb = b.data()['requestedAt'] as Timestamp?;
          return (ta?.millisecondsSinceEpoch ?? 0).compareTo(
            tb?.millisecondsSinceEpoch ?? 0,
          );
        });
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Requests (${docs.length})',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (snap.hasError)
              Text(
                'Could not load requests: ${snap.error}',
                style: const TextStyle(color: CharityConnectTheme.errorColor),
              )
            else if (docs.isEmpty)
              const Text(
                'No requests waiting.',
                style: TextStyle(color: CharityConnectTheme.secondaryTextColor),
              ),
            ...docs.map((r) {
              final d = r.data();
              final name = (d['name'] as String?) ?? 'Volunteer';
              return RequestCard(
                requestId: r.id,
                data: d,
                showEvent: showBranch,
                onApprove: () => onApprove(r.id, name),
                onDeny: () => onDeny(r.id, name),
              );
            }),
          ],
        );
      },
    );
  }
}

/// A pending event sign-up request with approve / deny buttons. Shows the
/// volunteer's ID and live red-flag status so admins can tell people apart.
class RequestCard extends StatelessWidget {
  final String requestId;
  final Map<String, dynamic> data;
  final VoidCallback onApprove;
  final VoidCallback onDeny;
  final bool showEvent;
  const RequestCard({
    super.key,
    required this.requestId,
    required this.data,
    required this.onApprove,
    required this.onDeny,
    this.showEvent = false,
  });

  @override
  Widget build(BuildContext context) {
    final name = (data['name'] as String?) ?? 'Volunteer';
    final subtitle = [
      if (showEvent) '${data['eventTitle']} · ${data['orgName']}',
      if ((data['viaOrgName'] ?? '').toString().isNotEmpty)
        'Through ${data['viaOrgName']}',
      _groupLabel(data) ?? (data['email'] as String? ?? ''),
    ].where((s) => s.isNotEmpty).join('\n');
    return _PersonCard(
      uid: data['uid'] as String,
      name: name,
      pfp: data['pfp'] as String?,
      volunteerId: (data['volunteerId'] as String?) ?? '',
      subtitle: subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Decline',
            onPressed: onDeny,
            icon: const Icon(
              Icons.close,
              color: CharityConnectTheme.errorColor,
            ),
          ),
          IconButton(
            tooltip: 'Approve',
            onPressed: onApprove,
            icon: const Icon(
              Icons.check_circle,
              color: CharityConnectTheme.successColor,
              size: 30,
            ),
          ),
        ],
      ),
    );
  }
}

class _PersonCard extends StatelessWidget {
  final String uid;
  final String name;
  final String? pfp;
  final String volunteerId;
  final String subtitle;
  final Widget trailing;
  const _PersonCard({
    required this.uid,
    required this.name,
    required this.pfp,
    required this.volunteerId,
    required this.subtitle,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: ListTile(
        onTap: () => VolunteerProfilePage.open(context, uid),
        leading: VolunteerAvatar(url: pfp),
        title: Row(
          children: [
            Flexible(child: Text(name, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 6),
            // Live red flag from the user's profile.
            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: VolunteerService.users.doc(uid).snapshots(),
              builder:
                  (context, s) =>
                      s.data?.data()?['redFlag'] == true
                          ? const RedFlagBadge(compact: true)
                          : const SizedBox.shrink(),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (volunteerId.isNotEmpty) ...[
              const SizedBox(height: 3),
              VolunteerIdChip(volunteerId),
            ],
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 3),
              Text(subtitle),
            ],
          ],
        ),
        trailing: trailing,
      ),
    );
  }
}
