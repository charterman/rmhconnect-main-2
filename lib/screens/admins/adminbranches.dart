import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';

class Adminbranches extends StatefulWidget {
  const Adminbranches({super.key});

  @override
  State<Adminbranches> createState() => _AdminbranchesState();
}

class _AdminbranchesState extends State<Adminbranches> {
  late TextEditingController namecontrol = TextEditingController();
  late TextEditingController loccontrol = TextEditingController();
  TextEditingController? _searchController = TextEditingController();
  String? _searchQuery = '';

  Future<void> addOrganizationBranch(String name, String location) async {
    try {
      await Session.db.collection('organizations').add({
        'name': name,
        'location': location,
      });

      print('Branch "$name" at "$location" added successfully.');
    } catch (e) {
      print('Failed to add branch: $e');
    }
  }

  /// Branches this user admins (role map entries whose value is 'admin'),
  /// kept live so a promotion or removal shows straight away.
  late final Stream<Set<String>> _adminOrgNames = () {
    final uid = Session.auth.currentUser?.uid;
    if (uid == null) return Stream.value(<String>{});
    return Session.db.collection('users').doc(uid).snapshots().map((doc) {
      final role = doc.data()?['role'];
      if (role is! Map) return <String>{};
      return role.entries
          .where((entry) => entry.value == 'admin')
          .map((entry) => entry.key.toString())
          .toSet();
    });
  }();

  /// Live list of all branches.
  late final Stream<QuerySnapshot> _orgs =
      Session.db.collection('organizations').snapshots();

  Widget _buildSearchAndFilter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: AppSearchField(
        controller: _searchController!,
        hintText: 'Search branches...',
        onChanged: (val) => setState(() => _searchQuery = val.toLowerCase()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: backgroundColor,
        title: Text("Charities", style: titling),
        centerTitle: true,
      ),

      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: StreamBuilder<Set<String>>(
            stream: _adminOrgNames,
            builder: (context, adminSnapshot) {
              if (adminSnapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }

              final adminOrgNames = adminSnapshot.data ?? {};

              return StreamBuilder<QuerySnapshot>(
                stream: _orgs,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return const Center(child: Text("No organizations found."));
                  }

                  // Filter orgs to only those the user is an admin of, then apply search
                  final orgDocs = snapshot.data!.docs.where((doc) {
                    final data = doc.data() as Map<String, dynamic>;
                    final String orgName = data['name'] ?? '';
                    if (!adminOrgNames.contains(orgName)) return false;
                    if (_searchQuery == null || _searchQuery!.isEmpty) return true;
                    return orgName.toLowerCase().contains(_searchQuery!);
                  }).toList();

                  return ListView(
                    children: [
                      _buildSearchAndFilter(),
                      if (orgDocs.isEmpty)
                        const EmptyState(
                          icon: Icons.groups_outlined,
                          message: "No branches found.",
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: orgDocs.length,
                          itemBuilder: (context, index) {
                            final data =
                            orgDocs[index].data() as Map<String, dynamic>;
                            final String nbname = data['name'] ?? 'Unknown Name';
                            final String nbloc =
                                data['location'] ?? 'Unknown Location';
                            final String? nburl = data['url'];

                            return OrgCard(
                              name: nbname,
                              photoUrl: nburl,
                              description: nbloc,
                              actionLabel: 'Manage branch',
                              onTap: () {
                                Navigator.pushNamed(
                                  context,
                                  '/admin_branch_details',
                                  arguments: {
                                    'name': nbname,
                                    'location': nbloc,
                                  },
                                );
                              },
                            );
                          },
                        ),
                    ],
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