import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/activity_history.dart';
import 'package:rmhconnect/services/badge_service.dart';

enum PostType { event, announcement }

/// Returns the names of every branch (organization) the signed-in user is
/// allowed to post to: branches where their role is 'admin', or every
/// branch if they are a 'super_admin'.
Future<List<String>> fetchPostableBranches() async {
  final uid = Session.auth.currentUser?.uid;
  if (uid == null) return [];

  final userDoc =
      await Session.db.collection('users').doc(uid).get();
  final roleField = userDoc.data()?['role'];

  Future<List<String>> allOrgNames() async {
    final orgsSnap =
        await Session.db.collection('organizations').get();
    final names = orgsSnap.docs
        .map((d) => d.data()['name'] as String?)
        .whereType<String>()
        .toList();
    names.sort();
    return names;
  }

  if (roleField is String) {
    if (roleField == 'super_admin') return allOrgNames();
    if (roleField == 'admin') {
      final loc = userDoc.data()?['location'] as String?;
      return (loc != null && loc.isNotEmpty) ? [loc] : [];
    }
    return [];
  }

  if (roleField is Map) {
    final roleMap = Map<String, dynamic>.from(roleField);
    final isSuperAdmin =
        roleMap.values.any((v) => v.toString() == 'super_admin');
    if (isSuperAdmin) return allOrgNames();

    final adminOrgs = roleMap.entries
        .where((e) => e.value.toString() == 'admin')
        .map((e) => e.key)
        .toList();
    adminOrgs.sort();
    return adminOrgs;
  }

  return [];
}

/// Opens the create-post bottom sheet, letting the admin choose an Event or
/// Announcement and which branch(es) it applies to. Returns true if a post
/// was created.
Future<bool> showCreatePostSheet(
  BuildContext context, {
  String? initialOrgName,
}) async {
  final branches = await fetchPostableBranches();

  if (!context.mounted) return false;

  if (branches.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("You aren't an admin of any branch yet."),
      ),
    );
    return false;
  }

  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (context) => _CreatePostSheet(
      branches: branches,
      initialOrgName: initialOrgName,
    ),
  );

  return result ?? false;
}

class _CreatePostSheet extends StatefulWidget {
  final List<String> branches;
  final String? initialOrgName;

  const _CreatePostSheet({required this.branches, this.initialOrgName});

  @override
  State<_CreatePostSheet> createState() => _CreatePostSheetState();
}

class _CreatePostSheetState extends State<_CreatePostSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _capacityController =
      TextEditingController(text: '${EventType.defaultCapacity(EventType.individual)}');

  PostType _type = PostType.event;
  String _eventType = EventType.individual;
  /// Badges a volunteer must hold to request this event (empty = anyone).
  final Set<String> _requiredBadges = {};
  late Set<String> _selectedBranches;
  DateTime _selectedDate = DateTime.now();
  TimeOfDay _selectedTime = TimeOfDay.now();
  /// Optional; events without one are assumed to last [EventTime.defaultLength].
  TimeOfDay? _endTime;
  bool _submitting = false;
  String? _branchError;

  @override
  void initState() {
    super.initState();
    _selectedBranches = {
      if (widget.initialOrgName != null &&
          widget.branches.contains(widget.initialOrgName))
        widget.initialOrgName!,
    };
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _capacityController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
    );
    if (picked != null) setState(() => _selectedTime = picked);
  }

  Future<void> _pickEndTime() async {
    final start = _startDateTime();
    final picked = await showTimePicker(
      context: context,
      initialTime: _endTime ??
          TimeOfDay.fromDateTime(start.add(EventTime.defaultLength)),
    );
    if (picked != null) setState(() => _endTime = picked);
  }

  DateTime _startDateTime() => DateTime(_selectedDate.year, _selectedDate.month,
      _selectedDate.day, _selectedTime.hour, _selectedTime.minute);

  /// The chosen end time, or start + 1 hour if none was chosen. An end time
  /// at or before the start time means the event ends the next day.
  DateTime _endDateTime() {
    final start = _startDateTime();
    final t = _endTime;
    if (t == null) return start.add(EventTime.defaultLength);
    var end = DateTime(start.year, start.month, start.day, t.hour, t.minute);
    if (!end.isAfter(start)) end = end.add(const Duration(days: 1));
    return end;
  }

  bool get _endsNextDay {
    final s = _startDateTime(), e = _endDateTime();
    return e.day != s.day || e.month != s.month || e.year != s.year;
  }

  Future<String?> _orgDocId(String orgName) async {
    final query = await Session.db
        .collection('organizations')
        .where('name', isEqualTo: orgName)
        .limit(1)
        .get();
    if (query.docs.isEmpty) return null;
    return query.docs.first.id;
  }

  Future<void> _submit() async {
    setState(() => _branchError = null);
    if (_selectedBranches.isEmpty) {
      setState(() => _branchError = "Select at least one branch");
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    setState(() => _submitting = true);

    try {
      final uid = Session.auth.currentUser?.uid;
      String postedBy = 'Unknown';
      if (uid != null) {
        final userDoc = await Session.db
            .collection('users')
            .doc(uid)
            .get();
        postedBy = userDoc.data()?['name'] ?? 'Unknown';
      }

      final combinedDateTime = _startDateTime();
      final endDateTime = _endDateTime();
      final lengthHours =
          (endDateTime.difference(combinedDateTime).inMinutes / 60 * 100)
                  .round() /
              100;

      // One id shared by every branch's copy, so screens that list several
      // branches can show the post once.
      final postGroupId = Session.db.collection('organizations').doc().id;

      for (final orgName in _selectedBranches) {
        final orgDocId = await _orgDocId(orgName);
        if (orgDocId == null) continue;

        if (_type == PostType.event) {
          final ref = await Session.db
              .collection('organizations')
              .doc(orgDocId)
              .collection('activities')
              .add({
            'title': _titleController.text.trim(),
            'description': _descriptionController.text.trim(),
            'dateTime': Timestamp.fromDate(combinedDateTime),
            'eventType': _eventType,
            'capacity': int.tryParse(_capacityController.text.trim()) ?? 0,
            'endDateTime': Timestamp.fromDate(endDateTime),
            'postGroupId': postGroupId,
            'durationHours': lengthHours,
            'requiredBadges': _requiredBadges.toList()..sort(),
          });
          await ref.update({'id': ref.id});
        } else {
          final ref = await Session.db
              .collection('organizations')
              .doc(orgDocId)
              .collection('announcements')
              .add({
            'description': _descriptionController.text.trim(),
            'url':
                "https://encrypted-tbn0.gstatic.com/images?q=tbn:ANd9GcTLn2vN-qAufnhM8t2e4OkZ6-m3Md6_Gk9B7g&s",
            'timestamp': Timestamp.fromDate(DateTime.now()),
            'postedBy': postedBy,
            'postGroupId': postGroupId,
          });
          await ref.update({'id': ref.id});
        }
      }

      final branches = _selectedBranches.join(', ');
      if (_type == PostType.event) {
        await ActivityHistory.log(ActivityHistory.events,
            'Posted event "${_titleController.text.trim()}" to $branches',
            actionUid: postGroupId);
      } else {
        final text = _descriptionController.text.trim();
        final preview = text.length > 40 ? '${text.substring(0, 40)}…' : text;
        await ActivityHistory.log(ActivityHistory.announcements,
            'Posted announcement to $branches: $preview',
            actionUid: postGroupId);
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("Failed to create post: $e")),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEvent = _type == PostType.event;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.grey[300],
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Text(
                  "Create Post",
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 16),
                SegmentedButton<PostType>(
                  segments: const [
                    ButtonSegment(
                      value: PostType.event,
                      label: Text("Event"),
                      icon: Icon(Icons.calendar_month),
                    ),
                    ButtonSegment(
                      value: PostType.announcement,
                      label: Text("Announcement"),
                      icon: Icon(Icons.campaign),
                    ),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                const SizedBox(height: 20),
                const Text(
                  "Post to which branch(es)?",
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: CharityConnectTheme.textColor,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.branches.map((org) {
                    final selected = _selectedBranches.contains(org);
                    return FilterChip(
                      label: Text(org),
                      selected: selected,
                      onSelected: (val) {
                        setState(() {
                          if (val) {
                            _selectedBranches.add(org);
                          } else {
                            _selectedBranches.remove(org);
                          }
                        });
                      },
                      selectedColor:
                          CharityConnectTheme.primaryColor.withOpacity(0.15),
                      checkmarkColor: CharityConnectTheme.primaryColor,
                      backgroundColor: Colors.grey.shade100,
                      labelStyle: TextStyle(
                        color: selected
                            ? CharityConnectTheme.primaryColor
                            : Colors.black87,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                      ),
                      side: BorderSide(
                        color: selected
                            ? CharityConnectTheme.primaryColor
                            : Colors.grey.shade300,
                      ),
                    );
                  }).toList(),
                ),
                if (_branchError != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _branchError!,
                    style: const TextStyle(color: Colors.red, fontSize: 12),
                  ),
                ],
                const SizedBox(height: 20),
                if (isEvent) ...[
                  TextFormField(
                    controller: _titleController,
                    decoration: const InputDecoration(labelText: "Event Name"),
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return "Please enter an event name";
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _pickDate,
                          icon: const Icon(Icons.calendar_today, size: 18),
                          label:
                              Text(DateFormat('MMM d, yyyy').format(_selectedDate)),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _pickTime,
                          icon: const Icon(Icons.access_time, size: 18),
                          label: Text(_selectedTime.format(context)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _pickEndTime,
                          icon: const Icon(Icons.timelapse, size: 18),
                          label: Text(_endTime == null
                              ? 'End time (default: 1 hour)'
                              : 'Ends ${_endTime!.format(context)}'
                                  '${_endsNextDay ? ' (next day)' : ''}'),
                        ),
                      ),
                      if (_endTime != null)
                        IconButton(
                          tooltip: 'Clear end time',
                          onPressed: () => setState(() => _endTime = null),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "Event type",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: CharityConnectTheme.textColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: EventType.individual,
                        label: Text("Individual shift"),
                        icon: Icon(Icons.person_outline),
                      ),
                      ButtonSegment(
                        value: EventType.group,
                        label: Text("Group event"),
                        icon: Icon(Icons.groups_outlined),
                      ),
                    ],
                    selected: {_eventType},
                    onSelectionChanged: (s) => setState(() {
                      _eventType = s.first;
                      _capacityController.text =
                          '${EventType.defaultCapacity(_eventType)}';
                    }),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _capacityController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _eventType == EventType.group
                          ? "Max groups"
                          : "Max volunteers",
                      helperText: "0 = no limit",
                    ),
                    validator: (val) {
                      final n = int.tryParse(val?.trim() ?? '');
                      if (n == null || n < 0) return "Enter 0 or more";
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "Required badges (optional)",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: CharityConnectTheme.textColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  StreamBuilder<List<String>>(
                    stream: BadgeService.catalog(),
                    builder: (context, snap) {
                      final names = snap.data ?? const <String>[];
                      if (names.isEmpty) {
                        return const Text(
                          "No badges yet. Give a volunteer a badge from their "
                          "profile (Members) to create one.",
                          style: TextStyle(
                              fontSize: 12.5,
                              color: CharityConnectTheme.secondaryTextColor),
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            "Only volunteers with every selected badge can request this event.",
                            style: TextStyle(
                                fontSize: 12.5,
                                color: CharityConnectTheme.secondaryTextColor),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final b in names)
                                FilterChip(
                                  label: Text(b),
                                  selected: _requiredBadges.contains(b),
                                  onSelected: (on) => setState(() => on
                                      ? _requiredBadges.add(b)
                                      : _requiredBadges.remove(b)),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: "Description"),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) {
                      return "Please enter a description";
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: CharityConnectTheme.primaryColor,
                    ),
                    child: _submitting
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : Text(
                            isEvent ? "Post Event" : "Post Announcement",
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
