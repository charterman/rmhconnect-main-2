import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/Events.dart';
import 'package:rmhconnect/screens/admins/volunteer_profile_page.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/activity_history.dart';

class memberlist extends StatelessWidget {
  final String pfp;
  final String uid;
  final String ? org;
  final String name;
  final String role;
  final String volunteerId;
  final bool redFlag;
  final bool isOffline;
  const memberlist({super.key, required this.name, required this.role, required this.pfp, required this.uid, this.org, this.volunteerId = '', this.redFlag = false, this.isOffline = false});

  @override
  Widget build(BuildContext context) {

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5.0),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(25.0),
        ),
        color: CharityConnectTheme.cardColor,
        child: InkWell(
          onTap: () => VolunteerProfilePage.open(context, uid),
          child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Row(
              children: [
                const PersonAvatar(radius: 30),
                SizedBox(width: 15),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
                        Text(isOffline ? '$role · offline' : role, style: const TextStyle(fontSize: 16, fontStyle: FontStyle.italic)),
                        if (volunteerId.isNotEmpty || redFlag) ...[
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, children: [
                            if (volunteerId.isNotEmpty) VolunteerIdChip(volunteerId),
                            if (redFlag) const RedFlagBadge(),
                          ]),
                        ],
                      ]
                  ),
                ),
                if (role == "user" && !isOffline)
                  PopupMenuButton<SampleItem>(
                    icon: const Icon(Icons.more_horiz,
                        color: Colors.black, size: 30),
                    itemBuilder: (BuildContext context) =>
                    <PopupMenuEntry<SampleItem>>[
                      PopupMenuItem(
                        value: SampleItem.itemOne,
                        onTap: () async {
                          String? moveorg = org ?? " ";
                          final doc = await Session.db.collection('users').doc(uid).get();
                          Map<String, dynamic> currentRole = {};
                          final data = doc.data();
                          if (data != null && data['role'] is Map) {
                            currentRole = Map<String, dynamic>.from(data['role']);
                          }
                          currentRole[moveorg] = "admin";
                          await Session.db
                              .collection('users')
                              .doc(uid)
                              .update({
                            "role": currentRole,
                          });
                          await ActivityHistory.log(ActivityHistory.promotions,
                              'Promoted $name to admin at $moveorg',
                              actionUid: uid);
                        },
                        child: Text('Promote'),
                      ),
                    ],
                  ),
                if (role == "admin")
                  PopupMenuButton<SampleItem>(
                    icon: const Icon(Icons.more_horiz,
                        color: Colors.black, size: 30),
                    itemBuilder: (BuildContext context) =>
                    <PopupMenuEntry<SampleItem>>[
                      PopupMenuItem(
                        value: SampleItem.itemOne,
                        onTap: () async {
                          String? moveorg = org ?? " ";
                          final doc = await Session.db.collection('users').doc(uid).get();
                          Map<String, dynamic> currentRole = {};
                          final data = doc.data();
                          if (data != null && data['role'] is Map) {
                            currentRole = Map<String, dynamic>.from(data['role']);
                          }
                          currentRole[moveorg] = "user";
                          await Session.db
                              .collection('users')
                              .doc(uid)
                              .update({
                            "role": currentRole,
                          });
                          await ActivityHistory.log(ActivityHistory.promotions,
                              'Demoted $name to volunteer at $moveorg',
                              actionUid: uid);
                        },
                        child: Text('Demote'),
                      ),
                    ],
                  ),
              ]

          ),
          ),
        ),

      ),
    );
  }
}