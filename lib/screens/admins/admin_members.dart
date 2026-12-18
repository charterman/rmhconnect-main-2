import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/screens/admins/memberlist.dart';
import 'package:rmhconnect/screens/admins/volunteer_profile_page.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/services/session.dart';

class AdminMembers extends StatefulWidget {
  final String orgName;
  const AdminMembers({super.key, required this.orgName});

  @override
  State<AdminMembers> createState() => _AdminMembersState();
}

class _AdminMembersState extends State<AdminMembers> {

  String resolveRole(DocumentSnapshot user) {
    final everyroleuser = user['role'];
    if (everyroleuser == null) return 'Unknown';
    if (everyroleuser is String) return everyroleuser;
    if (everyroleuser is Map) {
      final roleMap = Map<String, dynamic>.from(everyroleuser);
      return roleMap[widget.orgName]?.toString() ?? 'user';
    }
    return 'user';
  }

  Future<void> _addOfflineVolunteer() async {
    final formKey = GlobalKey<FormState>();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add offline volunteer'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'For volunteers without a phone or computer. They won\'t log in; admins sign them up for events.',
                  style: TextStyle(fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Enter a name' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Phone (optional)'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email (optional)'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: noteCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Admin note (optional)'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(context, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final uid = await VolunteerService.createOfflineVolunteer(
        name: nameCtrl.text,
        orgName: widget.orgName,
        phone: phoneCtrl.text,
        email: emailCtrl.text,
        note: noteCtrl.text,
      );
      if (!mounted) return;
      VolunteerProfilePage.open(context, uid);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not create profile: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: backgroundColor,
        onPressed: _addOfflineVolunteer,
        icon: const Icon(Icons.person_add_alt_1, color: Colors.white),
        label: const Text('Add offline volunteer', style: TextStyle(color: Colors.white)),
      ),
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: Text("Members", style: titling),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
          child: StreamBuilder<QuerySnapshot>(
            stream: Session.db
                .collection('users')
                .where('orgs', arrayContains: widget.orgName)
                .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                return const Center(child: Text("No members found."));
              }

              // Get the list of users
              final users = snapshot.data!.docs;

              // Sort so 'super_admin' appears first, then 'admin', then everyone else
              users.sort((a, b) {
                final roleA = resolveRole(a).toLowerCase();
                final roleB = resolveRole(b).toLowerCase();

                if (roleA == 'super_admin' && roleB != 'super_admin') return -1;
                if (roleA != 'super_admin' && roleB == 'super_admin') return 1;
                if (roleA == 'admin' && roleB != 'admin') return -1;
                if (roleA != 'admin' && roleB == 'admin') return 1;

                return 0;
              });

              return StreamBuilder<Set<String>>(
                stream: VolunteerService.flaggedUids(),
                builder: (context, flagSnap) {
              final flagged = flagSnap.data ?? const <String>{};
              return ListView.builder(
                shrinkWrap: true,
                itemCount: users.length,
                itemBuilder: (context, index) {
                  final user = users[index];
                  final uid = user.id;
                  final org = widget.orgName;
                  final data = user.data() as Map<String, dynamic>? ?? {};
                  final name = data['name'] ?? 'Unknown';
                  final role = resolveRole(user);

                  return memberlist(
                    name: name,
                    org: org,
                    uid: uid,
                    role: role,
                    pfp: "assets/images/person-icon.png",
                    volunteerId: (data[UserIdService.field] as String?) ?? '',
                    redFlag: flagged.contains(uid),
                    isOffline: data['isDummy'] == true,
                  );
                },
              );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}