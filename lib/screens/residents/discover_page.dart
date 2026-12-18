import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/residents/discovery.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/screens/residents/signuporg.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';

class DiscoveryPage extends StatefulWidget {
  const DiscoveryPage({super.key});

  @override
  State<DiscoveryPage> createState() => _DiscoveryPageState();
}

class _DiscoveryPageState extends State<DiscoveryPage> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: CharityConnectTheme.primaryColor,
        title: Text('Organizations', style: titling),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: AppSearchField(
              controller: _searchController,
              hintText: 'Search organizations...',
              onChanged: (val) => setState(() => _query = val.toLowerCase()),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: Session.db.collection('organizations').snapshots(),
              builder: (BuildContext context, AsyncSnapshot<QuerySnapshot> snapshot) {
                if (snapshot.hasError) {
                  return const EmptyState(icon: Icons.error_outline, message: 'Something went wrong.');
                }
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                final docs = snapshot.data!.docs.where((doc) {
                  if (_query.isEmpty) return true;
                  final data = doc.data() as Map<String, dynamic>;
                  final name = (data['name'] ?? '').toString().toLowerCase();
                  return name.contains(_query);
                }).toList();

                if (docs.isEmpty) {
                  return const EmptyState(icon: Icons.groups_outlined, message: 'No organizations found.');
                }

                return ListView.builder(
                  padding: const EdgeInsets.only(top: 4, bottom: 16),
                  itemCount: docs.length,
                  itemBuilder: (context, int index) {
                    final data = docs[index].data() as Map<String, dynamic>;

                    final name = data['name'] ?? 'No name';
                    final url = data['url'] ?? '';
                    final info = data['info'] ?? '';

                    return Discovery(
                      name: name,
                      photo: url,
                      info: info,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => Signuporg(photor: url, namee: name, linfo: info),
                          ),
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
