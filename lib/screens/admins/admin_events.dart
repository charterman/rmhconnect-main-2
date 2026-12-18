import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/admins/admin_get_events.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';

class AdminEvents extends StatelessWidget {
  final String orgName;
  const AdminEvents({super.key, required this.orgName});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: Text(orgName, style: titling),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            Text("Upcoming Events", style: mytextmed),
            AdminGetEvents(orgName: orgName),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: backgroundColor,
        onPressed: () => showCreatePostSheet(context, initialOrgName: orgName),
        child: const Icon(Icons.add),
      ),
    );
  }
}
