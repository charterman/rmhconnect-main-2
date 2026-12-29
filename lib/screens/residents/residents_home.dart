import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../constants.dart';
import '../../theme.dart';
import 'announcements_page.dart';
import 'package:rmhconnect/services/announcement_service.dart';
import 'event_detail_page.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/live_events.dart';
import 'package:rmhconnect/services/session.dart';

enum _TimeFilter { any, week, month }

class ResidentsHome extends StatefulWidget {
  const ResidentsHome({super.key});

  @override
  State<ResidentsHome> createState() => _ResidentsHomeState();
}

class _ResidentsHomeState extends State<ResidentsHome> {
  _TimeFilter _timeFilter = _TimeFilter.any;

  /// Upcoming events from the volunteer's charities and organizations, live.
  late final Stream<List<Map<String, dynamic>>> _events = watchMyEvents();

  /// Announcements feed, shared by the tab's unread count and the list.
  final AnnouncementFeed _announcements = AnnouncementFeed();

  @override
  void dispose() {
    _announcements.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _applyTimeFilter(List<Map<String, dynamic>> events) {
    if (_timeFilter == _TimeFilter.any) return events;
    final now = DateTime.now();
    final cutoff = _timeFilter == _TimeFilter.week
        ? now.add(const Duration(days: 7))
        : now.add(const Duration(days: 30));
    return events.where((e) {
      final dt = (e['dateTime'] as Timestamp?)?.toDate();
      return dt != null && dt.isBefore(cutoff);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
          backgroundColor: CharityConnectTheme.primaryColor,
          automaticallyImplyLeading: false,
          title: Text("Charity Connect", style: titling),
          centerTitle: true,
      ),
      body: DefaultTabController(
        length: 2,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: CharityConnectTheme.primaryColor,
              child: TabBar(
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white60,
                indicatorColor: Colors.white,
                indicatorWeight: 3,
                labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                tabs: [
                  const Tab(text: 'Upcoming Events'),
                  ListenableBuilder(
                    listenable: _announcements,
                    builder: (context, _) {
                      final n = _announcements
                          .unreadCount(Session.auth.currentUser?.uid);
                      return Tab(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Announcements'),
                            if (n > 0) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: CharityConnectTheme.errorColor,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text('$n',
                                    style: const TextStyle(
                                        color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Row(
                          children: [
                            PillChip(
                              label: 'Any Time',
                              selected: _timeFilter == _TimeFilter.any,
                              onTap: () => setState(() => _timeFilter = _TimeFilter.any),
                            ),
                            const SizedBox(width: 8),
                            PillChip(
                              label: 'This Week',
                              selected: _timeFilter == _TimeFilter.week,
                              onTap: () => setState(() => _timeFilter = _TimeFilter.week),
                            ),
                            const SizedBox(width: 8),
                            PillChip(
                              label: 'This Month',
                              selected: _timeFilter == _TimeFilter.month,
                              onTap: () => setState(() => _timeFilter = _TimeFilter.month),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: StreamBuilder<List<Map<String, dynamic>>>(
                          stream: _events,
                          builder: (context, snapshot) {
                            if (snapshot.connectionState == ConnectionState.waiting) {
                              return const Center(child: CircularProgressIndicator());
                            }

                            if (snapshot.hasError) {
                              return EmptyState(icon: Icons.error_outline, message: 'Error: ${snapshot.error}');
                            }

                            final events = _applyTimeFilter(snapshot.data ?? []);

                            if (events.isEmpty) {
                              return const EmptyState(
                                icon: Icons.event_busy,
                                message: 'No upcoming events in this range.',
                              );
                            }

                            return ListView.builder(
                              padding: const EdgeInsets.only(top: 6, bottom: 16),
                              itemCount: events.length,
                              itemBuilder: (context, index) {
                                final item = events[index];
                                final timestamp = item['dateTime'] as Timestamp?;
                                final title = item['title'] ?? 'No title';
                                final eventId = item['id'];
                                final orgId = item['orgId'];
                                final orgName = item['orgName'];
                                final orgLocation = item['orgLocation'];
                                final orgUrl = item['orgUrl'];

                                return StreamBuilder<DocumentSnapshot>(
                                  stream:
                                  Session.db
                                      .collection('organizations')
                                      .doc(orgId)
                                      .collection('activities')
                                      .doc(eventId)
                                      .collection('participants')
                                      .doc(Session.auth.currentUser?.uid)
                                      .snapshots(),
                                  builder: (context, joinSnapshot) {
                                    final isJoined = joinSnapshot.data?.exists ?? false;

                                    return EventCard(
                                      title: title,
                                      orgName: orgName,
                                      dateTime: timestamp?.toDate(),
                                      endDateTime: EventTime.endOf(Map<String, dynamic>.from(item)),
                                      hostedBy: VolunteerService.hostedByLine(Map<String, dynamic>.from(item)),
                                      location: orgLocation,
                                      imageUrl: orgUrl,
                                      isJoined: isJoined,
                                      onTap: () {
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder:
                                                (context) => EventDetailPage(
                                              eventId: eventId,
                                              orgId: orgId,
                                              eventData: item,
                                            ),
                                          ),
                                        );
                                      },
                                    );
                                  },
                                );
                              },
                            );
                          },
                        ),
                      ),
                    ],
                  ), // Events tab
                  AnnouncementsPage(feed: _announcements),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
