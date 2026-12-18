import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

import 'event_detail_page.dart';
import 'package:rmhconnect/services/live_events.dart';
import 'package:rmhconnect/services/session.dart';

class OrgGetInfoPast extends StatefulWidget {
  const OrgGetInfoPast({super.key});


  @override
  State<OrgGetInfoPast> createState() => _OrgGetInfoState();
}

class _OrgGetInfoState extends State<OrgGetInfoPast> {
  bool showPastEvents = true;

  /// One live stream per branch, kept across rebuilds.
  final Map<String, Stream<List<Map<String, dynamic>>>> _streams = {};
  Stream<List<Map<String, dynamic>>> _joinedEvents(String orgId) =>
      _streams.putIfAbsent(
          orgId, () => watchMyEventsInBranch(orgId, past: true));

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: Session.db
          .collection('users')
          .doc(Session.auth.currentUser!.uid)
          .snapshots(),
      builder: (context, userSnapshot) {
        if (userSnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (!userSnapshot.hasData || !userSnapshot.data!.exists) {
          return const Center(child: Text("User data not found"));
        }

        final userData = userSnapshot.data!.data() as Map<String, dynamic>;
        final location = userData['location'];

        if (location == null) {
          return const Center(child: Text("No location set for user"));
        }

        return StreamBuilder<QuerySnapshot>(
          stream: Session.db
              .collection('organizations')
              .where('name', isEqualTo: location)
              .snapshots(),
          builder: (context, orgSnapshot) {
            if (!orgSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }

            final organizations = orgSnapshot.data!.docs;
            if (organizations.isEmpty) {
              return const Center(child: Text("No organization found for your location"));
            }

            // Assuming only one org per name
            final orgDoc = organizations.first;

            return StreamBuilder<List<Map<String, dynamic>>>(
              stream: _joinedEvents(orgDoc.id),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }

                final allActivities = snapshot.data ?? [];
                if (allActivities.isEmpty) {
                  return Column(
                    children: [
                      const EmptyState(icon: Icons.history, message: 'No past events yet.'),
                    ],
                  );
                }

                return ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: allActivities.length,
                  itemBuilder: (context, index) {
                    final activity = allActivities[index];
                    return EventCard(
                      title: activity['title'] ?? 'Activity',
                      dateTime: (activity['dateTime'] as Timestamp?)?.toDate(),
                      endDateTime: EventTime.endOf(Map<String, dynamic>.from(activity)),
                      hostedBy: VolunteerService.hostedByLine(Map<String, dynamic>.from(activity)),
                      isJoined: true,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => EventDetailPage(
                              eventId: activity['id'],
                              orgId: activity['orgID'],
                              eventData: activity,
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
        );
      },
    );
  }
}
