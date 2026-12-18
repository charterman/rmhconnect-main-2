import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/theme.dart';

class AdminBranchDeatils extends StatefulWidget {
  final String name;
  final String location;
  const AdminBranchDeatils({super.key, required this.name, required this.location,});

  @override
  State<AdminBranchDeatils> createState() => _AdminBranchDeatilsState();
}

class _AdminBranchDeatilsState extends State<AdminBranchDeatils> {
  Widget _dashboardTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.grey.shade200),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: CharityConnectTheme.primaryColor.withOpacity(0.10),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: CharityConnectTheme.primaryColor, size: 26),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    label,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: CharityConnectTheme.textColor),
                  ),
                ),
                const Icon(Icons.chevron_right, color: CharityConnectTheme.secondaryTextColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: Text("Charity Details", style: titling),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: backgroundColor,
        onPressed: () => showCreatePostSheet(context, initialOrgName: widget.name),
        icon: const Icon(Icons.add, color: Colors.white),
        label: const Text("Post", style: TextStyle(color: Colors.white)),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
              decoration: BoxDecoration(
                color: CharityConnectTheme.primaryColor,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    widget.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.location_on_outlined, size: 14, color: Colors.white70),
                      const SizedBox(width: 4),
                      Text(widget.location, style: const TextStyle(fontSize: 14, color: Colors.white70)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _dashboardTile(
              icon: Icons.campaign_outlined,
              label: "Announcements",
              onTap: () => Navigator.pushNamed(
                context,
                '/admin_announcements',
                arguments: {'orgName': widget.name},
              ),
            ),
            _dashboardTile(
              icon: Icons.calendar_month,
              label: "Events",
              onTap: () => Navigator.pushNamed(
                context,
                '/admin_events',
                arguments: {'orgName': widget.name},
              ),
            ),
            _dashboardTile(
              icon: Icons.group,
              label: "Members",
              onTap: () => Navigator.pushNamed(
                context,
                '/admin_members',
                arguments: {'orgName': widget.name},
              ),
            ),
          ],
        ),
      ),
    );
  }
}
