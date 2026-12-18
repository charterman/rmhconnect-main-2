import 'dart:async';

import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/volunteer_service.dart';

class AdminHome extends StatefulWidget {
  const AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();

  // Filter state
  String _searchQuery = '';
  String _selectedOrg = 'All Orgs';
  List<String> _availableOrgs = ['All Orgs'];

  // Data
  List<Map<String, dynamic>> _allEvents = [];
  List<String> _adminOrgs = []; // orgs where this user's role value == 'admin'
  bool _isLoading = true;

  final FirebaseFirestore _db = Session.db;
  final FirebaseAuth _auth = Session.auth;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.toLowerCase());
    });
    _loadAdminDataAndEvents();
  }

  @override
  void dispose() {
    _cancelListeners();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // ── Data Loading ─────────────────────────────────────────────────────────────

  // Live listeners: the user's role, the branch list, and each visible
  // branch's events, so sign-ups, hosts and new events show up at once.
  final List<StreamSubscription> _subs = [];
  final Map<String, StreamSubscription> _orgSubs = {}; // key: orgId
  final Map<String, List<Map<String, dynamic>>> _eventsByOrgId = {};
  dynamic _role;
  bool _roleLoaded = false;
  bool _orgsLoaded = false;
  Map<String, String> _orgIdByName = {};

  void _cancelListeners() {
    for (final s in [..._subs, ..._orgSubs.values]) {
      s.cancel();
    }
    _subs.clear();
    _orgSubs.clear();
    _eventsByOrgId.clear();
  }

  /// (Re)starts the live listeners. Also used by pull-to-refresh.
  Future<void> _loadAdminDataAndEvents() async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) {
      setState(() => _isLoading = false);
      return;
    }
    _cancelListeners();
    _roleLoaded = false;
    _orgsLoaded = false;
    setState(() => _isLoading = true);

    _subs.add(_db.collection('users').doc(uid).snapshots().listen((snap) {
      _role = snap.data()?['role'];
      _roleLoaded = true;
      _syncBranches();
    }, onError: _onLoadError));

    _subs.add(_db.collection('organizations').snapshots().listen((snap) {
      _orgIdByName = {
        for (final d in snap.docs)
          if (d.data()['name'] is String) d.data()['name'] as String: d.id,
      };
      _orgsLoaded = true;
      _syncBranches();
    }, onError: _onLoadError));
  }

  void _onLoadError(Object e) {
    debugPrint('Error loading admin events: $e');
    if (mounted) setState(() => _isLoading = false);
  }

  /// Works out which branches to show (every branch for a super admin, else
  /// the branches this user admins) and listens to each one's events.
  void _syncBranches() {
    if (!_roleLoaded || !_orgsLoaded || !mounted) return;
    final role = _role;
    final isSuperAdmin = role == 'super_admin' ||
        (role is Map && role.values.any((v) => v.toString() == 'super_admin'));
    if (isSuperAdmin) {
      _adminOrgs = _orgIdByName.keys.toList()..sort();
    } else if (role is Map) {
      _adminOrgs = role.entries
          .where((e) => e.value.toString().toLowerCase() == 'admin')
          .map((e) => e.key.toString())
          .where(_orgIdByName.containsKey)
          .toList()
        ..sort();
    } else {
      _adminOrgs = [];
    }

    final wanted = {for (final org in _adminOrgs) _orgIdByName[org]!: org};
    for (final orgId in _orgSubs.keys.toList()) {
      if (!wanted.containsKey(orgId)) {
        _orgSubs.remove(orgId)?.cancel();
        _eventsByOrgId.remove(orgId);
      }
    }
    for (final entry in wanted.entries) {
      if (_orgSubs.containsKey(entry.key)) continue;
      final orgId = entry.key;
      _orgSubs[orgId] = _db
          .collection('organizations')
          .doc(orgId)
          .collection('activities')
          .snapshots()
          .listen((snap) {
        final org = wanted[orgId] ??
            _orgIdByName.entries
                .firstWhere((e) => e.value == orgId,
                    orElse: () => const MapEntry('', ''))
                .key;
        _eventsByOrgId[orgId] = snap.docs.map((doc) {
          final data = Map<String, dynamic>.from(doc.data());
          data['id'] = doc.id;
          data['org'] = org;
          data['orgId'] = orgId;
          data['date'] ??= data['dateTime'];
          return data;
        }).toList();
        _rebuildEvents();
      }, onError: _onLoadError);
    }
    _rebuildEvents();
  }

  void _rebuildEvents() {
    if (!mounted) return;
    final events = <Map<String, dynamic>>[
      for (final org in _adminOrgs)
        ...?_eventsByOrgId[_orgIdByName[org]],
    ];
    final merged = _mergeMultiBranchCopies(events)
      ..sort(
        (a, b) => _toDateTime(a['date']).compareTo(_toDateTime(b['date'])),
      );
    final allLoaded = _adminOrgs.every(
        (org) => _eventsByOrgId.containsKey(_orgIdByName[org]));
    setState(() {
      _allEvents = merged;
      _availableOrgs = ['All Orgs', ..._adminOrgs];
      if (!_availableOrgs.contains(_selectedOrg)) _selectedOrg = 'All Orgs';
      _isLoading = !allLoaded;
    });
  }

  /// A post sent to several branches is stored once per branch. Shows it as
  /// one card: copies share a `postGroupId` (newer posts) or, for older
  /// posts, the same title, start time and description. Each card gets
  /// `copies` (org, orgId, id per branch) and `orgs` (branch names).
  List<Map<String, dynamic>> _mergeMultiBranchCopies(
    List<Map<String, dynamic>> events,
  ) {
    String keyOf(Map<String, dynamic> e) {
      final group = e['postGroupId'];
      if (group is String && group.isNotEmpty) return 'g:$group';
      final start = e['dateTime'];
      final startKey =
          start is Timestamp ? start.millisecondsSinceEpoch : start.toString();
      return 'm:${e['title']}|$startKey|${e['description']}';
    }

    final merged = <Map<String, dynamic>>[];
    final open = <String, Map<String, dynamic>>{};
    for (final e in events) {
      final copy = {'org': e['org'], 'orgId': e['orgId'], 'id': e['id']};
      final key = keyOf(e);
      final card = open[key];
      // Two matching events in the same branch are separate events.
      if (card != null && !(card['orgs'] as List).contains(e['org'])) {
        (card['copies'] as List).add(copy);
        (card['orgs'] as List).add(e['org']);
        // Show everyone hosting any branch's copy.
        if (e['hosts'] is Map) {
          card['hosts'] = {
            ...Map<String, dynamic>.from(card['hosts'] ?? {}),
            ...Map<String, dynamic>.from(e['hosts'] as Map),
          };
        }
        continue;
      }
      final newCard = Map<String, dynamic>.from(e)
        ..['copies'] = [copy]
        ..['orgs'] = [e['org']];
      open[key] = newCard;
      merged.add(newCard);
    }
    return merged;
  }

  /// Opens the event's details. The details page gathers every branch the
  /// post is in, so there is no branch to pick.
  Future<void> _openEventDetails(Map<String, dynamic> event) async {
    await Navigator.pushNamed(
      context,
      '/admin_view_events',
      arguments: {'orgid': event['org'], 'eventid': event['id']},
    );
  }

  DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }

  // ── Sign-up Logic ─────────────────────────────────────────────────────────────

  /// Hosts (or stops hosting) the event on every branch it was posted to,
  /// including branches this admin doesn't manage.
  Future<void> _toggleHosting(Map<String, dynamic> event) async {
    final hosting = _isHosting(event);
    final title = event['name'] ?? event['title'];
    try {
      await VolunteerService.setHostingEverywhere(
          event['orgId'] as String, event['id'] as String, !hosting);
      _showSnack(hosting
          ? 'You are no longer hosting "$title"'
          : 'You are hosting "$title" in every branch it was posted to');
    } catch (e) {
      debugPrint('Hosting error: $e');
      _showSnack('Something went wrong. Please try again.', isError: true);
    }
  }

  /// True if the signed-in admin hosts this event (merged cards carry every
  /// branch's hosts in `hosts`).
  bool _isHosting(Map<String, dynamic> event) => VolunteerService.isHost(event);

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? Colors.red : Colors.green,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Filtering ─────────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> get _futureEvents {
    final now = DateTime.now();
    return _allEvents
        .where((e) => _toDateTime(e['date']).isAfter(now))
        .toList();
  }

  List<Map<String, dynamic>> _applySearchAndRole(
    List<Map<String, dynamic>> events,
  ) {
    return events.where((e) {
      final name = (e['name'] ?? e['title'] ?? '').toString().toLowerCase();
      final desc =
          (e['description'] ?? e['desc'] ?? '').toString().toLowerCase();
      final orgs = List<String>.from(
        (e['orgs'] ?? [e['org'] ?? '']).map((o) => o.toString()),
      );

      final matchesSearch =
          _searchQuery.isEmpty ||
          name.contains(_searchQuery) ||
          desc.contains(_searchQuery) ||
          orgs.any((o) => o.toLowerCase().contains(_searchQuery));

      final matchesOrg = _selectedOrg == 'All Orgs' || orgs.contains(_selectedOrg);

      return matchesSearch && matchesOrg;
    }).toList();
  }

  List<Map<String, dynamic>> get _upcomingFiltered {
    final now = DateTime.now();
    final cutoff = now.add(const Duration(days: 21));
    final base =
        _allEvents.where((e) {
          final d = _toDateTime(e['date']);
          return d.isAfter(now) && d.isBefore(cutoff);
        }).toList();
    return _applySearchAndRole(base);
  }

  List<Map<String, dynamic>> get _laterFiltered {
    final cutoff = DateTime.now().add(const Duration(days: 21));
    final base =
        _allEvents
            .where((e) => _toDateTime(e['date']).isAfter(cutoff))
            .toList();
    return _applySearchAndRole(base);
  }

  List<Map<String, dynamic>> get _allFiltered =>
      _applySearchAndRole(_futureEvents);

  // ── UI ────────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: backgroundColor,
        title: Text("RMHConnect", style: titling),
        centerTitle: true,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
          tabs: const [
            Tab(text: "Upcoming"),
            Tab(text: "Future"),
            Tab(text: "All Events"),
          ],
        ),
      ),
      body:
          _isLoading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                children: [
                  _buildSearchAndFilter(),
                  Expanded(
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        _buildEventList(
                          _upcomingFiltered,
                          emptyMessage:
                              'No upcoming events in the next 3 weeks.',
                        ),
                        _buildEventList(
                          _laterFiltered,
                          emptyMessage: 'No events scheduled beyond 3 weeks.',
                        ),
                        _buildEventList(
                          _allFiltered,
                          emptyMessage: 'No future events found.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
    );
  }

  Widget _buildSearchAndFilter() {
    return Container(
      color: backgroundColor.withOpacity(0.05),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(
        children: [
          // Search bar
          TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: 'Search events...',
              prefixIcon: const Icon(Icons.search),
              suffixIcon:
                  _searchQuery.isNotEmpty
                      ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                      : null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: Colors.grey.shade300),
              ),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 10,
                horizontal: 12,
              ),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          // Org filter chips
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _availableOrgs.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final org = _availableOrgs[index];
                final selected = _selectedOrg == org;
                return ChoiceChip(
                  label: Text(org),
                  selected: selected,
                  onSelected: (_) => setState(() => _selectedOrg = org),
                  selectedColor: backgroundColor,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : Colors.black87,
                    fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEventList(
    List<Map<String, dynamic>> events, {
    required String emptyMessage,
  }) {
    if (events.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.event_busy, size: 56, color: Colors.grey.shade400),
              const SizedBox(height: 12),
              Text(
                emptyMessage,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 15),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAdminDataAndEvents,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        itemCount: events.length,
        itemBuilder: (context, index) => _buildEventCard(events[index]),
      ),
    );
  }

  Widget _buildEventCard(Map<String, dynamic> event) {
    final isSignedUp = _isHosting(event);
    final hostedBy = VolunteerService.hostedByLine(event);
    final eventName =
        (event['name'] ?? event['title'] ?? 'Unnamed Event').toString();
    final description =
        (event['description'] ?? event['desc'] ?? '').toString();
    final orgs = List<String>.from(
      (event['orgs'] ?? [event['org'] ?? '']).map((o) => o.toString()),
    );
    final org = orgs.length <= 1
        ? (orgs.isEmpty ? '' : orgs.first)
        : '${orgs.first} +${orgs.length - 1}';
    final date = _toDateTime(event['date']);
    final now = DateTime.now();
    // Count calendar days, not 24-hour periods: an event two days away at an
    // earlier time of day must not read "Tomorrow".
    final daysUntil = DateTime(date.year, date.month, date.day)
        .difference(DateTime(now.year, now.month, now.day))
        .inDays;

    String dateLabel;
    if (daysUntil == 0) {
      dateLabel = 'Today';
    } else if (daysUntil == 1) {
      dateLabel = 'Tomorrow';
    } else if (daysUntil == -1) {
      dateLabel = 'Yesterday';
    } else if (daysUntil > 1 && daysUntil < 7) {
      dateLabel = 'In $daysUntil days';
    } else {
      dateLabel = '${date.month}/${date.day}/${date.year}';
    }
    if (event['dateTime'] is Timestamp) {
      dateLabel += ' · ${EventTime.timeRange(date, EventTime.endOf(event))}';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        // Same event details page admins open from their branch's Events.
        onTap: () => _openEventDetails(event),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Date badge
              Container(
                width: 52,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: backgroundColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  children: [
                    Text(
                      '${date.day}',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: backgroundColor,
                      ),
                    ),
                    Text(
                      _monthAbbr(date.month),
                      style: TextStyle(fontSize: 12, color: backgroundColor),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Event details
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eventName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (description.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                    if (hostedBy.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.star_outline,
                              size: 13, color: backgroundColor),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              hostedBy,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                color: backgroundColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 6),
                    // Wrap, not Row: long branch names plus the time do
                    // not fit on one line on phones, so the time moves down.
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _pill(org, Icons.group_outlined),
                        Text(
                          dateLabel,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              // Sign-up icon
              Tooltip(
                message: isSignedUp ? 'Stop hosting' : 'Host this event',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleHosting(event),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color:
                          isSignedUp
                              ? Colors.green.shade50
                              : Colors.grey.shade100,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isSignedUp
                          ? Icons.check_circle
                          : Icons.add_circle_outline,
                      color: isSignedUp ? Colors.green : Colors.grey.shade500,
                      size: 26,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(String label, IconData icon) {
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: backgroundColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: backgroundColor),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: backgroundColor),
            ),
          ),
        ],
      ),
    );
  }

  String _monthAbbr(int month) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return months[month - 1];
  }
}
