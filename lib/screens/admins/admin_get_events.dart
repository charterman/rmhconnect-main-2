import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/screens/Events.dart';
import 'package:rmhconnect/services/session.dart';

class AdminGetEvents extends StatefulWidget {
  final String orgName;

  const AdminGetEvents({super.key, required this.orgName});

  @override
  State<AdminGetEvents> createState() => _AdminGetEventsState();
}

class _AdminGetEventsState extends State<AdminGetEvents> {
  String get orgName => widget.orgName;

  /// The branch's upcoming events, kept live (one listener for the page).
  late final Stream<QuerySnapshot<Map<String, dynamic>>?> _activities =
      Stream.fromFuture(
        Session.db
            .collection('organizations')
            .where('name', isEqualTo: orgName)
            .limit(1)
            .get(),
      ).asyncExpand((orgQuery) {
        if (orgQuery.docs.isEmpty) {
          return Stream<QuerySnapshot<Map<String, dynamic>>?>.value(null);
        }
        return Session.db
            .collection('organizations')
            .doc(orgQuery.docs.first.id)
            .collection('activities')
            .where('dateTime', isGreaterThan: Timestamp.now())
            .orderBy('dateTime')
            .snapshots();
      });

  String _formatDate(Timestamp timestamp) {
    return DateFormat('MMMM d, yyyy').format(timestamp.toDate());
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>?>(
      stream: _activities,
      builder: (context, activitySnapshot) {
        if (activitySnapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (activitySnapshot.hasData && activitySnapshot.data == null) {
          return const Center(child: Text("Organization not found"));
        }

        if (activitySnapshot.data == null ||
            activitySnapshot.data!.docs.isEmpty) {
          return const Center(child: Text("No upcoming events"));
        }

        final activities = activitySnapshot.data!.docs;

        return ListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: activities.length,
          itemBuilder: (context, index) {
            final activity = activities[index];
            final title = activity['title'] ?? 'Event';
            final description = activity['description'] ?? 'No description';
            final dateTime = activity['dateTime'] as Timestamp;
            final eventID = activity.id;

            return Events(
              eventID: eventID,
              orgName: orgName,
              evname: title,
              evdescrip: description,
              evtime: EventTime.timeRange(
                dateTime.toDate(),
                EventTime.endOf(activity.data()),
              ),
              evdate: _formatDate(dateTime),
              evtimeunchanged: dateTime,
            );
          },
        );
      },
    );
  }
}
