import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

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
  List<String> _signedUpEventIds = [];
  List<String> _adminOrgs = []; // orgs where this user's role value == 'admin'
  bool _isLoading = true;

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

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
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // ── Data Loading ─────────────────────────────────────────────────────────────

  Future<void> _loadAdminDataAndEvents() async {
    setState(() => _isLoading = true);
    try {
      final uid = _auth.currentUser?.uid;
      if (uid == null) return;

      // 1. Read users/{uid} → 'role' field
      //    'role' is a map: { orgName: 'admin' | 'user', ... }
      //    We only want orgs where the value is 'admin'.
      final userDoc = await _db.collection('users').doc(uid).get();
      final userData = userDoc.data() ?? {};

      final Map<String, dynamic> roleMap =
      Map<String, dynamic>.from(userData['role'] ?? {});

      // Keep only orgs where this user is an admin
      _adminOrgs = roleMap.entries
          .where((e) => e.value.toString().toLowerCase() == 'admin')
          .map((e) => e.key)
          .toList();

      // 2. Pull existing sign-ups for this user
      final signupSnap = await _db
          .collection('eventSignups')
          .where('adminId', isEqualTo: uid)
          .get();
      _signedUpEventIds =
          signupSnap.docs.map((d) => d.data()['eventId'] as String).toList();

      // 3. Fetch all events for every org this user admins
      //    Events are stored under events/{orgName}/orgEvents (subcollection)
      //    OR as a top-level collection filtered by 'org' field — adjust as needed.
      final List<Map<String, dynamic>> events = [];

      for (final org in _adminOrgs) {
        final snap = await _db
            .collection('events')
            .where('org', isEqualTo: org)
            .get();

        for (final doc in snap.docs) {
          final data = Map<String, dynamic>.from(doc.data());
          data['id'] = doc.id;
          data['org'] = org; // ensure org tag is always present
          events.add(data);
        }
      }

      // Deduplicate by event id (in case an event appears under multiple orgs)
      final seen = <String>{};
      final uniqueEvents = events.where((e) => seen.add(e['id'] as String)).toList();

      // Sort ascending by date
      uniqueEvents.sort((a, b) =>
          _toDateTime(a['date']).compareTo(_toDateTime(b['date'])));

      setState(() {
        _allEvents = uniqueEvents;
        _availableOrgs = ['All Orgs', ..._adminOrgs];
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Error loading admin events: $e');
      setState(() => _isLoading = false);
    }
  }

  DateTime _toDateTime(dynamic value) {
    if (value is Timestamp) return value.toDate();
    if (value is String) return DateTime.tryParse(value) ?? DateTime.now();
    return DateTime.now();
  }

  // ── Sign-up Logic ─────────────────────────────────────────────────────────────

  Future<void> _toggleSignup(Map<String, dynamic> event) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    final eventId = event['id'] as String;
    final isSignedUp = _signedUpEventIds.contains(eventId);

    try {
      if (isSignedUp) {
        // Remove signup
        final snap = await _db
            .collection('eventSignups')
            .where('adminId', isEqualTo: uid)
            .where('eventId', isEqualTo: eventId)
            .get();
        for (final doc in snap.docs) {
          await doc.reference.delete();
        }
        setState(() => _signedUpEventIds.remove(eventId));
        _showSnack('Removed from "${event['name'] ?? event['title']}"');
      } else {
        // Add signup
        await _db.collection('eventSignups').add({
          'adminId': uid,
          'eventId': eventId,
          'org': event['org'],
          'signedUpAt': FieldValue.serverTimestamp(),
        });
        setState(() => _signedUpEventIds.add(eventId));
        _showSnack('Signed up for "${event['name'] ?? event['title']}"');
      }
    } catch (e) {
      debugPrint('Sign-up error: $e');
      _showSnack('Something went wrong. Please try again.', isError: true);
    }
  }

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
      List<Map<String, dynamic>> events) {
    return events.where((e) {
      final name =
      (e['name'] ?? e['title'] ?? '').toString().toLowerCase();
      final desc =
      (e['description'] ?? e['desc'] ?? '').toString().toLowerCase();
      final org = (e['org'] ?? '').toString();

      final matchesSearch = _searchQuery.isEmpty ||
          name.contains(_searchQuery) ||
          desc.contains(_searchQuery) ||
          org.toLowerCase().contains(_searchQuery);

      final matchesOrg =
          _selectedOrg == 'All Orgs' || org == _selectedOrg;

      return matchesSearch && matchesOrg;
    }).toList();
  }

  List<Map<String, dynamic>> get _upcomingFiltered {
    final now = DateTime.now();
    final cutoff = now.add(const Duration(days: 21));
    final base = _allEvents.where((e) {
      final d = _toDateTime(e['date']);
      return d.isAfter(now) && d.isBefore(cutoff);
    }).toList();
    return _applySearchAndRole(base);
  }

  List<Map<String, dynamic>> get _laterFiltered {
    final cutoff = DateTime.now().add(const Duration(days: 21));
    final base = _allEvents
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
        title: Text("Charity Connect", style: titling),
        centerTitle: true,
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle:
          const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          tabs: const [
            Tab(text: "Upcoming"),
            Tab(text: "Future"),
            Tab(text: "All Events"),
          ],
        ),
      ),
      body: _isLoading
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
                  emptyMessage:
                  'No events scheduled beyond 3 weeks.',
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
              suffixIcon: _searchQuery.isNotEmpty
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
              contentPadding:
              const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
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
                  onSelected: (_) =>
                      setState(() => _selectedOrg = org),
                  selectedColor: backgroundColor,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : Colors.black87,
                    fontWeight: selected
                        ? FontWeight.bold
                        : FontWeight.normal,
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
    final eventId = event['id'] as String;
    final isSignedUp = _signedUpEventIds.contains(eventId);
    final eventName =
    (event['name'] ?? event['title'] ?? 'Unnamed Event').toString();
    final description =
    (event['description'] ?? event['desc'] ?? '').toString();
    final org = (event['org'] ?? '').toString();
    final date = _toDateTime(event['date']);
    final now = DateTime.now();
    final daysUntil = date.difference(now).inDays;

    String dateLabel;
    if (daysUntil == 0) {
      dateLabel = 'Today';
    } else if (daysUntil == 1) {
      dateLabel = 'Tomorrow';
    } else if (daysUntil < 7) {
      dateLabel = 'In $daysUntil days';
    } else {
      dateLabel =
      '${date.month}/${date.day}/${date.year}';
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      elevation: 2,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _toggleSignup(event),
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
                      style: TextStyle(
                        fontSize: 12,
                        color: backgroundColor,
                      ),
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
                            fontSize: 13, color: Colors.grey.shade600),
                      ),
                    ],
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        _pill(org, Icons.group_outlined),
                        const Spacer(),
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
                message: isSignedUp ? 'Cancel sign-up' : 'Sign up',
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: isSignedUp
                        ? Colors.green.shade50
                        : Colors.grey.shade100,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isSignedUp
                        ? Icons.check_circle
                        : Icons.add_circle_outline,
                    color:
                    isSignedUp ? Colors.green : Colors.grey.shade500,
                    size: 26,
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
          Text(
            label,
            style: TextStyle(fontSize: 11, color: backgroundColor),
          ),
        ],
      ),
    );
  }

  String _monthAbbr(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return months[month - 1];
  }
}