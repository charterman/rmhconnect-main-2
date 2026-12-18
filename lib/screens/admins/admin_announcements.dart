import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';

class AdminAnnouncements extends StatefulWidget {
  final String orgName;
  const AdminAnnouncements({super.key, required this.orgName});

  @override
  State<AdminAnnouncements> createState() => _AdminAnnouncementsState();
}

class _AdminAnnouncementsState extends State<AdminAnnouncements> {
  late String postname = "Unknowner";
  /// This branch's announcements, newest first, kept live.
  late final Stream<List<Map<String, dynamic>>> _announcements = Stream.fromFuture(
    Session.db
        .collection('organizations')
        .where('name', isEqualTo: widget.orgName)
        .limit(1)
        .get(),
  ).asyncExpand((orgQuery) {
    if (orgQuery.docs.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.error(
          Exception("No organization found with name: ${widget.orgName}"));
    }
    return Session.db
        .collection('organizations')
        .doc(orgQuery.docs.first.id)
        .collection('announcements')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map((snap) => snap.docs.map((doc) => doc.data()).toList());
  });

  /// The list updates itself; kept for callers after create/delete.
  void _refreshAnnouncements() {}

  Future<void> deleteAnnouncementByUid(String orgName, String uid) async {
    try {
      final orgQuery = await Session.db
          .collection('organizations')
          .where('name', isEqualTo: orgName)
          .limit(1)
          .get();

      if (orgQuery.docs.isEmpty) {
        print("No organization found with name: $orgName");
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text("No organization found with name: $orgName")
            )
        );
        return;
      }

      final orgId = orgQuery.docs.first.id;

      final announcementRef = Session.db
          .collection('organizations')
          .doc(orgId)
          .collection('announcements')
          .doc(uid);

      final docSnapshot = await announcementRef.get();

      if (docSnapshot.exists) {
        await announcementRef.delete();
        print("Announcement with UID '$uid' deleted successfully from organization '$orgName'.");
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text("Announcement with UID '$uid' deleted successfully from organization '$orgName'.")
            )
        );
      } else {
        print("No announcement found with UID: $uid under organization: $orgName");
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content: Text("No announcement found with UID: $uid under organization: $orgName")
            )
        );
      }
    } catch (e) {
      print("Error deleting announcement: $e");
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text("No announcement found with UID: $uid under organization: $orgName")
          )
      );
    }
  }

  Future<bool?> showDeleteConfirmationDialog(BuildContext context, String orgName, String uid) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Confirm Announcement Deletion"),
        content: const Text("Are you sure you want to delete this announcement?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () async {
              await deleteAnnouncementByUid(orgName, uid);
              Navigator.of(context).pop(true);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text("Delete announcement"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: Text(widget.orgName, style: titling),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Text("Announcements", style: mytextmed),
          const SizedBox(height: 10),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _announcements,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(child: Text('Error: ${snapshot.error}'));
                }

                final announcements = snapshot.data ?? [];

                if (announcements.isEmpty) {
                  return const Center(child: Text('No announcements available'));
                }

                return ListView.builder(
                  itemCount: announcements.length,
                  itemBuilder: (context, index) {
                    final item = announcements[index];
                    // final imgUrl = item['url'];
                    final imgUrl = "https://e7.pngegg.com/pngimages/981/645/png-clipart-default-profile-united-states-computer-icons-desktop-free-high-quality-person-icon-miscellaneous-silhouette.png";
                    final description = item['description'];
                    final timestamp = item['timestamp'] as Timestamp?;
                    final date = timestamp?.toDate();
                    final announceUID = item['id'];
                    final postedBy = item['postedBy'] ?? 'Unknowner';


                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20.0),
                      child: Card(
                        color: CharityConnectTheme.cardColor,
                        elevation: 5,
                        margin: const EdgeInsets.symmetric(vertical: 15),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12.0),
                          child: ListTile(
                            leading: const PersonAvatar(radius: 22),
                            title: Text(description ?? 'No description'),
                            subtitle: Column(
                              children: [
                                Text(
                                  date != null
                                      ? DateFormat.yMMMd().add_jm().format(date)
                                      : 'No timestamp',
                                ),
                                Text(
                                  'Posted by: $postedBy',
                                  style: const TextStyle(fontStyle: FontStyle.italic, fontSize: 12),
                                ),
                              ],
                            ),
                            trailing: GestureDetector(
                              onTap: () async {
                                final confirmed = await showDeleteConfirmationDialog(context, widget.orgName, announceUID);
                                if (confirmed == true) {
                                  _refreshAnnouncements();
                                }
                              },
                              child: const Icon(Icons.delete, color: Colors.red, size: 30),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: backgroundColor,
        onPressed: () async {
          final created = await showCreatePostSheet(
            context,
            initialOrgName: widget.orgName,
          );
          if (created) _refreshAnnouncements();
        },
        child: const Icon(Icons.add, color: Colors.white,),
      ),
    );
  }
}

