import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/services/badge_service.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';

class EventDetailPage extends StatefulWidget {
  final String eventId;
  final String orgId;
  final Map<String, dynamic> eventData;

  const EventDetailPage({
    super.key,
    required this.eventId,
    required this.orgId,
    required this.eventData,
  });

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  bool isJoined = false;
  bool isLoading = true;
  String? requestStatus; // pending / denied, or null when there is none
  int? spotsLeft; // null = no limit
  Map<String, dynamic> _me = const {}; // signed-in volunteer's profile (badges)

  /// Live copy of the event (hosts, times, capacity), starting from what the
  /// list passed in.
  late Map<String, dynamic> _event = widget.eventData;
  int _filled = 0;
  final List<StreamSubscription> _subs = [];

  String get _eventType => EventType.of(_event);

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// Keeps the page in step with the database: the event itself, who has a
  /// spot, and this user's request, so changes by anyone show up at once.
  void _listen() {
    final user = Session.auth.currentUser;
    final eventRef = VolunteerService.eventRef(widget.orgId, widget.eventId);

    _subs.add(eventRef.snapshots().listen((snap) {
      final data = snap.data();
      if (data == null || !mounted) return;
      setState(() {
        _event = {...widget.eventData, ...data};
        _updateSpotsLeft();
      });
    }));

    _subs.add(eventRef.collection('participants').snapshots().listen((snap) {
      if (!mounted) return;
      setState(() {
        _filled = snap.docs.length;
        isJoined = user != null && snap.docs.any((d) => d.id == user.uid);
        _updateSpotsLeft();
        isLoading = false;
      });
    }, onError: (e) {
      debugPrint('Error loading participants: $e');
      if (mounted) setState(() => isLoading = false);
    }));

    if (user != null) {
      _subs.add(VolunteerService.users.doc(user.uid).snapshots().listen((snap) {
        if (!mounted) return;
        setState(() => _me = snap.data() ?? const {});
      }, onError: (_) {}));
      _subs.add(VolunteerService.requests
          .doc(VolunteerService.requestId(widget.eventId, user.uid))
          .snapshots()
          .listen((snap) {
        if (!mounted) return;
        final status = snap.data()?['status'] as String?;
        setState(() =>
            requestStatus = status == RequestStatus.approved ? null : status);
      }, onError: (_) {}));
    }
  }

  void _updateSpotsLeft() {
    final cap = VolunteerService.capacityOf(_event);
    spotsLeft = cap > 0 ? (cap - _filled).clamp(0, cap) : null;
  }

  /// Status is kept live by [_listen]; this just ends the loading state after
  /// the user's own action.
  Future<void> checkJoinStatus() async {
    if (mounted) setState(() => isLoading = false);
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// For group events, asks for the group's name and size.
  Future<({String name, int size})?> _askGroupDetails() async {
    final nameCtrl = TextEditingController();
    final sizeCtrl = TextEditingController(text: '5');
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your group'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                    labelText: 'Group name (e.g. church, school, company)'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter a group name' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: sizeCtrl,
                keyboardType: TextInputType.number,
                decoration:
                    const InputDecoration(labelText: 'How many people?'),
                validator: (v) {
                  final n = int.tryParse(v?.trim() ?? '');
                  return (n == null || n < 1) ? 'Enter a number' : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Send request'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    return (name: nameCtrl.text.trim(), size: int.parse(sizeCtrl.text.trim()));
  }

  Future<void> toggleJoinEvent() async {
    final user = Session.auth.currentUser;
    if (user == null) {
      _snack('Please log in to join events');
      return;
    }

    try {
      if (isJoined || requestStatus == RequestStatus.pending) {
        setState(() => isLoading = true);
        final wasJoined = isJoined;
        await VolunteerService.withdraw(widget.orgId, widget.eventId);
        _snack(wasJoined ? 'You have left the event' : 'Request cancelled');
      } else {
        ({String name, int size})? group;
        if (_eventType == EventType.group) {
          group = await _askGroupDetails();
          if (group == null) return;
        }
        setState(() => isLoading = true);
        await VolunteerService.requestToJoin(
          orgId: widget.orgId,
          eventId: widget.eventId,
          eventData: _event,
          groupName: group?.name,
          groupSize: group?.size,
        );
        _snack('Request sent! A staff member will review it.');
      }
    } on CapacityFullException catch (e) {
      _snack(e.message);
    } on MissingBadgeException catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Error: $e');
    }
    await checkJoinStatus();
  }

  ({String label, Color color, IconData icon}) get _statusBadge {
    if (isJoined) {
      return (label: 'Approved', color: CharityConnectTheme.successColor, icon: Icons.check_circle);
    }
    if (requestStatus == RequestStatus.pending) {
      return (label: 'Pending', color: CharityConnectTheme.warningColor, icon: Icons.hourglass_top);
    }
    if (requestStatus == RequestStatus.denied) {
      return (label: 'Not approved', color: CharityConnectTheme.errorColor, icon: Icons.block);
    }
    return (label: 'Not joined', color: CharityConnectTheme.secondaryTextColor, icon: Icons.info_outline);
  }

  bool get _isFull => spotsLeft != null && spotsLeft! <= 0;

  List<String> get _missingBadges => BadgeService.missing(_me, _event);
  bool get _lacksBadge => _missingBadges.isNotEmpty;

  String get _buttonLabel {
    if (isJoined) return 'Leave Event';
    if (requestStatus == RequestStatus.pending) return 'Cancel Request';
    if (requestStatus == RequestStatus.denied) return 'Request not approved';
    if (_isFull) return 'Event Full';
    if (_lacksBadge) return 'Badge needed';
    return _eventType == EventType.group ? 'Request Group Spot' : 'Request to Join';
  }

  bool get _buttonEnabled =>
      !isLoading &&
      (isJoined ||
          requestStatus == RequestStatus.pending ||
          (requestStatus == null && !_isFull && !_lacksBadge));

  String _formatDateTime(Timestamp timestamp) {
    final date = timestamp.toDate();
    return '${DateFormat('EEEE, MMMM d, yyyy').format(date)} · '
        '${EventTime.timeRange(date, EventTime.endOf(_event))}';
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: CharityConnectTheme.primaryColor.withOpacity(0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: CharityConnectTheme.primaryColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    color: CharityConnectTheme.secondaryTextColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: CharityConnectTheme.textColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eventData = _event;
    final title = eventData['title'] ?? 'No Title';
    final description = eventData['description'] ?? 'No description available';
    final dateTime = eventData['dateTime'] as Timestamp?;
    final rawUrl = eventData['url'];
    final String? imageUrl = rawUrl is String ? rawUrl : null;

    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: CharityConnectTheme.primaryColor,
            pinned: true,
            expandedHeight: HeaderImage.isUsable(imageUrl) ? 200 : 0,
            leading: const ImageBackButton(),
            flexibleSpace: HeaderImage.isUsable(imageUrl)
                ? FlexibleSpaceBar(
                    background: HeaderImage(url: imageUrl, fallbackIcon: Icons.event),
                  )
                : null,
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: CharityConnectTheme.textColor,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _statusBadge.color,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_statusBadge.icon, size: 13, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(
                              _statusBadge.label,
                              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  if (dateTime != null) ...[
                    _infoRow(Icons.calendar_today, 'Date & Time', _formatDateTime(dateTime)),
                    const SizedBox(height: 10),
                  ],
                  if (VolunteerService.hostsOf(eventData).isNotEmpty) ...[
                    _infoRow(
                      Icons.star_outline,
                      'Hosted by',
                      VolunteerService.hostsOf(eventData)
                          .map((h) => '${h.name} (${VolunteerService.hostRoleLabel(h.role)})')
                          .join('\n'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  _infoRow(
                    _eventType == EventType.group ? Icons.groups_outlined : Icons.person_outline,
                    'Type',
                    EventType.label(_eventType),
                  ),
                  const SizedBox(height: 10),
                  if (spotsLeft != null) ...[
                    _infoRow(
                      Icons.event_seat_outlined,
                      'Spots left',
                      _isFull
                          ? 'Full'
                          : '$spotsLeft ${EventType.spotNoun(_eventType, spotsLeft!)}',
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (BadgeService.requiredFor(eventData).isNotEmpty) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Badges needed',
                            style: TextStyle(
                              fontSize: 11,
                              color: CharityConnectTheme.secondaryTextColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final b in BadgeService.requiredFor(eventData))
                                PermissionBadgeChip(b,
                                    missing: _missingBadges.contains(b)),
                            ],
                          ),
                          if (_lacksBadge && !isJoined && requestStatus == null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _missingBadges.length == 1
                                  ? 'You need the "${_missingBadges.first}" badge to join. Please ask a staff member.'
                                  : 'You need these badges to join: ${_missingBadges.join(', ')}. Please ask a staff member.',
                              style: const TextStyle(
                                  fontSize: 14,
                                  color: CharityConnectTheme.errorColor),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (requestStatus == RequestStatus.pending && !isJoined) ...[
                    const Text(
                      'Your request has been sent. A staff member will review it soon.',
                      style: TextStyle(fontSize: 14, color: CharityConnectTheme.secondaryTextColor),
                    ),
                    const SizedBox(height: 10),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'About This Event',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: CharityConnectTheme.textColor),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    description,
                    style: const TextStyle(fontSize: 14.5, color: CharityConnectTheme.secondaryTextColor, height: 1.5),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      onPressed: _buttonEnabled ? toggleJoinEvent : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: (isJoined || requestStatus == RequestStatus.pending)
                            ? CharityConnectTheme.errorColor
                            : CharityConnectTheme.primaryColor,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: isLoading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5),
                            )
                          : Text(
                              _buttonLabel,
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
