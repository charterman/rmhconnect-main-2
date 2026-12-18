import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/live_events.dart';

class AnnouncementsPage extends StatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {

  /// Last 30 days of announcements from the volunteer's branches, live.
  late final Stream<List<Map<String, dynamic>>> _announcements = () {
    final now = DateTime.now();
    final since = Timestamp.fromDate(
        DateTime(now.year, now.month, now.day).subtract(const Duration(days: 30)));
    return watchJoinedBranchCollection(
      collection: 'announcements',
      query: (q) => q
          .where('timestamp', isGreaterThanOrEqualTo: since)
          .orderBy('timestamp'),
      sortField: 'timestamp',
      newestFirst: true,
    );
  }();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _announcements,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return EmptyState(icon: Icons.error_outline, message: 'Error: ${snapshot.error}');
        }

        final announcements = snapshot.data ?? [];

        if (announcements.isEmpty) {
          return const EmptyState(
            icon: Icons.campaign_outlined,
            message: 'No announcements from your organizations yet.',
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          itemCount: announcements.length,
          itemBuilder: (context, index) {
            final item = announcements[index];
            final description = item['description'] ?? 'No description';
            final timestamp = item['timestamp'] as Timestamp?;
            final poster = item['postedBy'] ?? 'Unknown';
            final orgName = item['orgName'];

            return AnnouncementCard(
              description: description,
              orgName: orgName,
              postedBy: poster,
              timestamp: timestamp?.toDate(),
            );
          },
        );
      },
    );
  }
}
