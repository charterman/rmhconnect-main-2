import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/ProfilePhoto.dart';
import 'package:rmhconnect/screens/residents/org_get_info_past.dart';
import 'package:rmhconnect/screens/residents/org_get_info.dart';
import 'package:rmhconnect/screens/messages/new_message_page.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/screens/residents/tutorial_page.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/widgets/account_settings_sheet.dart';

import 'discovery.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/badge_service.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool informationLoaded = false;
  User? user;
  String name = '';
  dynamic role; // Can be a String (e.g. 'admin') or a Map (e.g. {'Springfield': 'admin'})
  String email = '';
  String userId = '';
  num hoursVolunteered = 0;
  int shiftsCompleted = 0;
  List<String> badges = [];
  String location = '';
  bool locationPressed = false;
  List<String> orgNames = [];
  bool isLoading = true;
  bool showPastEvents = false;
  List<Map<String, dynamic>> joinedOrganizations = [];
  List<Map<String, dynamic>> upcomingActivities = [];
  File? _imageFile;
  String? profileImageUrl;

  @override
  void initState(){
    super.initState();
    user = Session.auth.currentUser;
    init();
    //look thru user profile, get field, fills joinedOrgs
    fillJoinedOrgs();



  }

  Future<void> fillJoinedOrgs() async{
    final user = Session.auth.currentUser;

    final joinedOrgs = await Session.db // Fetch
        .collection('users')
        .doc(user?.uid)
        .get();

    final tempJoinedOrgs = joinedOrgs.data()?['orgs'] ?? []; // ??[] makes empty list

    for (int i = 0; i < tempJoinedOrgs.length; i++){
      final querySnapshot = await Session.db.collection("organizations").where('name', isEqualTo: tempJoinedOrgs[i]).get();
      for (var docSnapshot in querySnapshot.docs) {
        setState(() {
          joinedOrganizations.add(docSnapshot.data());
        });
      }
    }
  }

  Future<void> init() async{
    final user = Session.auth.currentUser;
    if (user != null) {
      final userDoc = await Session.db
          .collection('users')
          .doc(user.uid)
          .get();

      setState(() {
        try{
          profileImageUrl = userDoc['profileImageUrl'];
        }catch(e){
          profileImageUrl = null;
          Session.db
              .collection('users')
              .doc(user.uid)
              .update({
            'profileImageUrl': profileImageUrl
          });
        }
      });

      setState(() {
        try{
          name = (userDoc.data()?['name'] as String?) ?? '';
          final rawRole = userDoc['role'];
          if (rawRole is String) {
            role = rawRole;
          } else if (rawRole is Map) {
            role = Map<String, dynamic>.from(rawRole);
          } else {
            role = '';
          }
          email = (userDoc.data()?['email'] as String?) ?? '';
          hoursVolunteered = (userDoc.data()?['hoursVolunteered'] as num?) ?? 0;
          shiftsCompleted = (userDoc.data()?['shiftsCompleted'] as num?)?.toInt() ?? 0;
          badges = BadgeService.heldBy(userDoc.data());
          location = (userDoc.data()?['location'] as String?) ?? '';
          loadOrgNames();
        }catch(e){
          name = '';
          role = '';
          email = '';
          location = '';
        }
        informationLoaded = true;
      });
      _loadUserId(user.uid);
    }

  }

  Future<void> _loadUserId(String uid) async {
    try {
      final id = await UserIdService.ensureUserId(uid);
      if (mounted && id != null) setState(() => userId = id);
    } catch (_) {}
  }

  Future<void> loadOrgNames() async {
    final snapshot =
    await Session.db.collection('organizations').get();
    final names = snapshot.docs
        .map((doc) => doc.data()['name'] as String?)
        .whereType<String>()
        .toList();

    setState(() {
      orgNames = names;
      isLoading = false;
      print("Loaded $orgNames successfully");
    });
  }

  void _showSettingsMenu() => showAccountSettingsSheet(
        context,
        onReplayTutorial: () => TutorialPage.open(context),
      );


  Future<void> _saveProfile() async {
    if (user == null) return;

    try {
      String? profileImageUrl;

      // Upload new image if selected
      if (_imageFile != null) {
        profileImageUrl = await _uploadProfileImage();
        if (profileImageUrl == null) {
          throw Exception('Failed to upload image');
        }
      }

      // Update user profile in Firestore
      final updateData = {
        'profileImageUrl': profileImageUrl ?? '',
      };

      // Only update image URL if we have a new one
      if (profileImageUrl != null) {
        updateData['profileImageUrl'] = profileImageUrl;
      }

      await Session.db
          .collection('users')
          .doc(user!.uid)
          .update(updateData);

      setState(() {
        _imageFile = null; // Clear the selected file
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated successfully!')),
      );
    } catch (e) {
      setState(() {
        print(e.toString());
      });
    }
  }


  Future<void> _pickImage() async {
    if (!kPhotoUploadsEnabled) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Changing your photo is temporarily unavailable.')),
      );
      return;
    }
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (picked != null) {
      setState(() {
        _imageFile = File(picked.path);
      });
      _saveProfile();
    }
  }

  Future<String?> _uploadProfileImage() async {
    if (_imageFile == null || user == null) return null;

    try {
      final storageRef = Session.storage.ref().child(
        'profile_images/${user!.uid}/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );

      await storageRef.putFile(_imageFile!);
      return await storageRef.getDownloadURL();
    } catch (e) {
      print('Error uploading image: $e');
      return null;
    }
  }

  /// Returns a human-readable string for [role] regardless of whether it is a
  /// plain String (e.g. 'admin') or a Map (e.g. {'Springfield': 'admin',
  /// 'Shelbyville': 'user'}).  For a map each entry is shown as "key: value".
  String _getRoleDisplayString() {
    if (role == null || role == '') return '';
    if (role is String) return role as String;
    if (role is Map) {
      return (role as Map).entries
          .map((e) => '${e.key}: ${e.value}')
          .join(', ');
    }
    return role.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        backgroundColor: CharityConnectTheme.backgroundColor,
        appBar: AppBar(
            automaticallyImplyLeading: false,
            backgroundColor: CharityConnectTheme.primaryColor,
            title: Text("My Profile", style: titling),
            centerTitle: true,
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: IconButton(
                  icon: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withOpacity(0.20),
                    ),
                    child: const Icon(Icons.settings, color: Colors.white, size: 20),
                  ),
                  onPressed: _showSettingsMenu,
                ),
              ),
            ]
        ),
        body: Center(
            child: Column(
                children: [
                  informationLoaded ?
                  Container(
                    color: CharityConnectTheme.primaryColor,
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    width: double.infinity,
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                              GestureDetector(
                                  onTap: _pickImage,
                                  child: Profilephoto(
                                    pfp: "assets/images/person-icon.png",
                                    imageUrl: profileImageUrl,
                                    radius: 40,
                                  )
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(name, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Colors.white)),
                                      if (_getRoleDisplayString().isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(_getRoleDisplayString(), style: const TextStyle(fontSize: 13, color: Colors.white70)),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(email, style: const TextStyle(fontSize: 13, color: Colors.white70), overflow: TextOverflow.ellipsis),
                                      if (userId.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        SelectableText('ID: $userId', style: const TextStyle(fontSize: 13, color: Colors.white70)),
                                      ],
                                      const SizedBox(height: 4),
                                      Text(
                                        '${hoursVolunteered % 1 == 0 ? hoursVolunteered.toInt() : hoursVolunteered.toStringAsFixed(1)} ${hoursVolunteered == 1 ? 'hour' : 'hours'} · $shiftsCompleted ${shiftsCompleted == 1 ? 'shift' : 'shifts'}',
                                        style: const TextStyle(fontSize: 13, color: Colors.white, fontWeight: FontWeight.w600),
                                      ),
                                      if (badges.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            for (final b in badges)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: Colors.white.withOpacity(0.18),
                                                  borderRadius: BorderRadius.circular(20),
                                                ),
                                                child: Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    const Icon(Icons.verified_outlined, size: 13, color: Colors.white),
                                                    const SizedBox(width: 4),
                                                    Text(b, style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w600)),
                                                  ],
                                                ),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ]
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.mail_outline, color: Colors.white),
                                tooltip: 'Message a user',
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => const NewMessagePage()),
                                  );
                                },
                              ),
                        ]
                    ),
                  )
                      : Center(child: CircularProgressIndicator()),

                  SizedBox(height: 20),

                  DefaultTabController(
                    length: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TabBar(
                          labelColor: CharityConnectTheme.primaryColor,
                          unselectedLabelColor: CharityConnectTheme.secondaryTextColor,
                          indicatorColor: CharityConnectTheme.primaryColor,
                          tabs: const [
                            Tab(text: 'Organizations'),
                            Tab(text: 'Events')
                          ],
                        ),
                        SizedBox(
                          height: resizedHeight(context, 3880/8), //resizedHeight(context, 550),
                          child: TabBarView(
                            children: [
                              // Organizations Tab
                              joinedOrganizations.isEmpty
                                  ? const EmptyState(icon: Icons.groups_outlined, message: 'No organizations joined yet.')
                                  : ListView.builder(
                                itemCount: joinedOrganizations.length,
                                itemBuilder: (context, index) {
                                  final org = joinedOrganizations[index];
                                  final discoveryName = (org['name'] as String?) ?? '';
                                  final discoveryPhoto = org['url'] as String?;
                                  final discoveryInfo = org['info'] as String?;
                                  return Discovery(name: discoveryName, photo: discoveryPhoto, info: discoveryInfo);
                                },
                              ),
                              // Upcoming Activities Tab
                              Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10.0, horizontal: 12.0),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Row(
                                          children: [
                                            PillChip(
                                              label: 'Joined',
                                              selected: !showPastEvents,
                                              onTap: () => setState(() => showPastEvents = false),
                                            ),
                                            const SizedBox(width: 8),
                                            PillChip(
                                              label: 'Past',
                                              selected: showPastEvents,
                                              onTap: () => setState(() => showPastEvents = true),
                                            ),
                                          ],
                                        ),
                                        IconButton(
                                          onPressed: () {
                                            setState(() {
                                              // Force refresh
                                            });
                                          },
                                          icon: const Icon(Icons.refresh),
                                        ),
                                      ],
                                    ),
                                  ),
                                  SingleChildScrollView(
                                    child: Column(
                                      children: [
                                        if(showPastEvents == false)
                                          OrgGetInfo()
                                        else
                                          OrgGetInfoPast()
                                      ],
                                    ),
                                  )
                                ],
                              )
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                ]
            )
        )
    );
  }
}