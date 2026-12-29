import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/constants.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

class SuperAdminBranches extends StatefulWidget {
  const SuperAdminBranches({super.key});

  @override
  State<SuperAdminBranches> createState() => _SuperAdminBranchesState();
}

class _SuperAdminBranchesState extends State<SuperAdminBranches> {
  late TextEditingController namecontrol = TextEditingController();
  late TextEditingController loccontrol = TextEditingController();

  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Adds a branch; refuses a name another branch already uses.
  Future<bool> addOrganizationBranch(String name, String location) async {
    try {
      await OrgDirectory.create(name, location);
      _snack('Added "${name.trim()}"');
      return true;
    } on StateError catch (e) {
      _snack(e.message);
    } catch (e) {
      _snack('Could not add the charity: $e');
    }
    return false;
  }

  /// Deletes only this branch (by its ID), not others with a similar name.
  Future<void> deleteBranch(String id, String name) async {
    try {
      await OrgDirectory.delete(id);
      _snack('Deleted "$name"');
    } catch (e) {
      _snack('Could not delete the charity: $e');
    }
  }

  Future<bool?> showDeleteConfirmationDialog(
      BuildContext context, String branchId, String branchName) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text("Confirm Deletion"),
        content: Text("Are you sure you want to permanently delete the Charity '$branchName'?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop(true);
              deleteBranch(branchId, branchName);
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text("Delete"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: backgroundColor,
          title: Text("Charities", style: titling),
          centerTitle: true,
        ),
        floatingActionButton: FloatingActionButton(
          backgroundColor: backgroundColor,
          onPressed: (){
            showDialog(
                context: context,
                builder: (BuildContext context){
                  return AlertDialog(
                      title: Text("Create New Charity"),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextField(
                            controller: namecontrol,
                            decoration: InputDecoration(
                              labelText: "New Charity Name",
                            ),
                          ),
                          SizedBox(height: 20),
                          TextField(
                            controller: loccontrol,
                            decoration: InputDecoration(
                              labelText: "New Charity Location",
                            ),
                          ),
                          SizedBox(height: 20),
                          Row(
                            children: [
                              OutlinedButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  namecontrol.clear();
                                  loccontrol.clear();
                                },
                                child: Text("Cancel"),
                              ),
                              SizedBox(width: 20),
                              OutlinedButton(
                                onPressed: () async {
                                  final added = await addOrganizationBranch(
                                      namecontrol.text, loccontrol.text);
                                  if (!added) return; // keep the dialog open
                                  namecontrol.clear();
                                  loccontrol.clear();
                                  if (context.mounted) Navigator.pop(context);
                                },
                                child: Text("Create"),
                              ),
                            ],
                          )
                        ],
                      )
                  );
                }
            );
          },
          child: Icon(Icons.add, color: Colors.white,),
        ),
        body: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18.0),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: AppSearchField(
                    controller: _searchController,
                    hintText: 'Search by name or location...',
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                  ),
                ),
                Expanded(child: StreamBuilder<QuerySnapshot>(
                stream: Session.db.collection('organizations').snapshots(),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                    return const Center(child: Text("No organizations found."));
                  }

                  final orgDocs = snapshot.data!.docs
                      .where((d) => Branch(d.id, d.data() as Map<String, dynamic>)
                          .matches(_query))
                      .toList()
                    ..sort((a, b) => ((a.data() as Map)['name'] ?? '')
                        .toString()
                        .toLowerCase()
                        .compareTo(((b.data() as Map)['name'] ?? '')
                            .toString()
                            .toLowerCase()));
                  if (orgDocs.isEmpty) {
                    return const Center(child: Text("No charities match your search."));
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 80),
                    itemCount: orgDocs.length,
                    itemBuilder: (context, index) {
                      final data = orgDocs[index].data() as Map<String, dynamic>;
                      final String nbname = data['name'] ?? 'Unknown Name';
                      final String nbloc = data['location'] ?? 'Unknown Location';

                      return GestureDetector(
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
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(25.0),
                          ),
                          color: CharityConnectTheme.cardColor,
                          child: ListTile(
                            leading: const Icon(Icons.home, color: CharityConnectTheme.primaryColor),
                            title: Text(nbname, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                            subtitle: Text(nbloc, style: const TextStyle(fontSize: 18, fontStyle: FontStyle.italic)),
                            trailing: GestureDetector(
                                onTap: () async {
                                  showDeleteConfirmationDialog(
                                      context, orgDocs[index].id, nbname);
                                },
                                child: const Icon(Icons.delete, color: Colors.red, size: 30),
                              )
                          ),
                        ),
                      );
                    },
                  );
                },
              )),
              ]),
            )
        )
    );
  }
}
