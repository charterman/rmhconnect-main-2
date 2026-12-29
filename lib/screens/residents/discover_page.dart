import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/residents/discovery.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/screens/residents/signuporg.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/screens/partners/partner_orgs_page.dart';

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
        title: Text('Charities', style: titling),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Material(
              color: CharityConnectTheme.accentColor.withOpacity(0.10),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const PartnerOrgsPage())),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.groups_2, color: CharityConnectTheme.accentColor),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Volunteering with a school, company or club? Find your organization',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Icon(Icons.chevron_right, color: CharityConnectTheme.accentColor),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: AppSearchField(
              controller: _searchController,
              hintText: 'Search by name or location...',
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
                  return Branch(doc.id, doc.data() as Map<String, dynamic>)
                      .matches(_query.trim());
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
