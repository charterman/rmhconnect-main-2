import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/ProfilePhoto.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/screens/messages/new_message_page.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/widgets/account_settings_sheet.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/services/roles.dart';

// ─── Design constants ────────────────────────────────────────────────────────
const Color kHeaderBlue = Color(0xFF0B3BA3);
const Color kTextDark   = Color(0xFF1A1A2E);
const Color kSubtleGrey = Color(0xFF6B7280);

const Map<String, Color> kTypeBadgeColor = {
  'events':        Color(0xFF0B3BA3),
  'promotions':    Color(0xFF6A0DAD),
  'announcements': Color(0xFF0B6E4F),
};

const Map<String, IconData> kTypeIcon = {
  'events':        Icons.event,
  'promotions':    Icons.local_offer,
  'announcements': Icons.campaign,
};

// ─── Data model ──────────────────────────────────────────────────────────────
class HistoryEntry {
  final String type;
  final String title;
  final String actionUid;
  final DateTime timestamp;

  const HistoryEntry({
    required this.type,
    required this.title,
    required this.actionUid,
    required this.timestamp,
  });
}

// ─── Widget ───────────────────────────────────────────────────────────────────
class AdminProfile extends StatefulWidget {
  const AdminProfile({super.key});

  @override
  State<AdminProfile> createState() => _AdminProfileState();
}

class _AdminProfileState extends State<AdminProfile> {
  User? user;
  bool informationLoaded = false;

  String name     = '';
  String role     = '';
  String email    = '';
  String userId   = '';
  String location = '';
  File?   _imageFile;
  String? profileImageUrl;

  List<HistoryEntry> _allHistory   = [];
  bool _historyLoading             = true;
  String? _selectedHistoryFilter;

  List<String> _managedBranches = [];
  bool _branchesLoading         = true;

  static const List<String> _historyTypes = [
    'events',
    'promotions',
    'announcements',
  ];

  String resolveRole(dynamic roleField, {String? orgName}) {
    if (roleField == null) return 'Unknown';
    if (roleField is String) return roleField;
    if (roleField is Map) {
      final roleMap = Map<String, dynamic>.from(roleField);
      if (orgName != null) return roleMap[orgName]?.toString() ?? 'user';
      if (roleMap.values.any((r) => r.toString() == 'super_admin')) return 'super_admin';
      if (roleMap.values.any((r) => r.toString() == 'admin'))       return 'admin';
      if (roleMap.values.isNotEmpty) return roleMap.values.first.toString();
    }
    return 'user';
  }

  @override
  void initState() {
    super.initState();
    user = Session.auth.currentUser;
    _init();
  }

  Future<void> _init() async {
    final currentUser = Session.auth.currentUser;
    if (currentUser == null) return;

    final userDoc = await Session.db
        .collection('users')
        .doc(currentUser.uid)
        .get();

    setState(() {
      try { profileImageUrl = userDoc['profileImageUrl']; }
      catch (_) {
        profileImageUrl = null;
        Session.db
            .collection('users')
            .doc(currentUser.uid)
            .update({'profileImageUrl': null});
      }

      try {
        name     = userDoc['name']     ?? '';
        role     = resolveRole(userDoc['role']); // refined below
        email    = userDoc['email']    ?? '';
        location = userDoc['location'] ?? '';
        _loadHistory(currentUser.uid);
      } catch (_) {
        name = role = email = location = '';
      }
      informationLoaded = true;
    });

    // Drop admin roles for branches that no longer exist, so the badge
    // doesn't say "Admin" for someone who admins nothing.
    final liveRole = await Roles.withoutDeletedBranches(userDoc.data());
    if (!mounted) return;
    setState(() => role = resolveRole(liveRole));
    _loadManagedBranches();
    _loadUserId(currentUser.uid);
  }

  Future<void> _loadUserId(String uid) async {
    try {
      final id = await UserIdService.ensureUserId(uid);
      if (mounted && id != null) setState(() => userId = id);
    } catch (_) {}
  }

  Future<void> _loadManagedBranches() async {
    final branches = await fetchPostableBranches();
    if (!mounted) return;
    setState(() {
      _managedBranches = branches;
      _branchesLoading = false;
    });
  }

  Future<void> _loadHistory(String uid) async {
    setState(() => _historyLoading = true);

    final List<HistoryEntry> entries = [];

    for (final type in _historyTypes) {
      try {
        final doc = await Session.db
            .collection('users')
            .doc(uid)
            .collection('history')
            .doc(type)
            .get();

        if (!doc.exists) continue;

        final actionField = doc.data()?['action'];
        if (actionField == null) continue;

        final actionMap = Map<String, dynamic>.from(actionField as Map);

        for (final entry in actionMap.entries) {
          try {
            final val       = Map<String, dynamic>.from(entry.value as Map);
            final rawTs     = val['timestamp'];
            final title     = val['title']?.toString()     ?? entry.key;
            final actionUid = val['actionuid']?.toString() ?? '';

            DateTime ts;
            if (rawTs is Timestamp) {
              ts = rawTs.toDate();
            } else if (rawTs is String) {
              ts = DateTime.tryParse(rawTs) ?? DateTime(1970);
            } else {
              ts = DateTime(1970);
            }

            entries.add(HistoryEntry(
              type:      type,
              title:     title,
              actionUid: actionUid,
              timestamp: ts,
            ));
          } catch (_) {}
        }
      } catch (_) {}
    }

    entries.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    setState(() {
      _allHistory     = entries;
      _historyLoading = false;
    });
  }

  void _showSettingsMenu() => showAccountSettingsSheet(context);

  Future<void> _saveProfile() async {
    if (user == null) return;
    try {
      String? newImageUrl;
      if (_imageFile != null) {
        newImageUrl = await _uploadProfileImage();
        if (newImageUrl == null) throw Exception('Failed to upload image');
      }
      final updateData = <String, dynamic>{};
      if (newImageUrl != null) updateData['profileImageUrl'] = newImageUrl;
      await Session.db
          .collection('users')
          .doc(user!.uid)
          .update(updateData);
      setState(() {
        if (newImageUrl != null) profileImageUrl = newImageUrl;
        _imageFile = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Profile updated successfully!')),
        );
      }
    } catch (e) {
      debugPrint(e.toString());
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
    final picked = await picker.pickImage(source: ImageSource.gallery, imageQuality: 80);
    if (picked != null) {
      setState(() => _imageFile = File(picked.path));
      _saveProfile();
    }
  }

  Future<String?> _uploadProfileImage() async {
    if (_imageFile == null || user == null) return null;
    try {
      final ref = Session.storage.ref().child(
        'profile_images/${user!.uid}/${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await ref.putFile(_imageFile!);
      return await ref.getDownloadURL();
    } catch (e) {
      debugPrint('Error uploading image: $e');
      return null;
    }
  }

  String _formatTimestamp(DateTime dt) {
    final now  = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inHours   < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays    < 1) return '${diff.inHours}h ago';
    if (diff.inDays    < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  @override
  Widget build(BuildContext context) {
    final filtered = _selectedHistoryFilter == null
        ? _allHistory
        : _allHistory.where((e) => e.type == _selectedHistoryFilter).toList();

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: kHeaderBlue,
        elevation: 0,
        title: const Text(
          'My Profile',
          style: TextStyle(
            color:      Colors.white,
            fontSize:   20,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: IconButton(
              icon: Container(
                width: 36, height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withOpacity(0.20),
                ),
                child: const Icon(Icons.settings, color: Colors.white, size: 20),
              ),
              onPressed: _showSettingsMenu,
            ),
          ),
        ],
      ),
      body: informationLoaded
          ? CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _buildProfileHeader()),
          SliverToBoxAdapter(child: _buildManagingSection()),
          SliverToBoxAdapter(child: _buildSectionHeader('Activity History', Icons.history)),
          SliverToBoxAdapter(child: _buildHistoryFilterBar()),
          _buildHistorySliver(filtered),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      )
          : const Center(child: CircularProgressIndicator(color: kHeaderBlue)),
    );
  }

  Widget _buildProfileHeader() {
    return Container(
      decoration: const BoxDecoration(
        color: kHeaderBlue,
        borderRadius: BorderRadius.only(
          bottomLeft:  Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: _pickImage,
            child: Stack(
              children: [
                CircleAvatar(
                  radius: 46,
                  backgroundColor: Colors.white.withOpacity(0.30),
                  child: PersonAvatar(
                    imageUrl: profileImageUrl,
                    radius: 42,
                  ),
                ),
                if (kPhotoUploadsEnabled) Positioned(
                  bottom: 2, right: 2,
                  child: Container(
                    width: 24, height: 24,
                    decoration: BoxDecoration(
                      color:  Colors.white,
                      shape:  BoxShape.circle,
                      border: Border.all(color: kHeaderBlue, width: 1.5),
                    ),
                    child: const Icon(Icons.camera_alt, size: 13, color: kHeaderBlue),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color:      Colors.white,
                    fontSize:   20,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                _profileChip(Icons.shield_outlined, _capitalize(role)),
                const SizedBox(height: 6),
                _profileChip(Icons.email_outlined, email),
                if (userId.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _profileChip(Icons.badge_outlined, userId),
                ],

              ],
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
        ],
      ),
    );
  }

  Widget _profileChip(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Colors.white70),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  Widget _buildManagingSection() {
    if (_branchesLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator(color: kHeaderBlue)),
      );
    }
    if (_managedBranches.isEmpty) return const SizedBox.shrink();

    final isSuperAdmin = role == 'super_admin';
    final branchLabel = isSuperAdmin
        ? 'All Branches'
        : _managedBranches.join(', ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: kHeaderBlue,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isSuperAdmin ? 'SUPER ADMIN' : 'MANAGING',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              branchLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              '${_managedBranches.length} branch${_managedBranches.length == 1 ? '' : 'es'}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => showCreatePostSheet(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: kHeaderBlue,
                ),
                icon: const Icon(Icons.add),
                label: const Text(
                  'Post New Event / Announcement',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: kHeaderBlue),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontSize:   16,
              fontWeight: FontWeight.w700,
              color:      kTextDark,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _filterChip(label: 'All', value: null),
            ..._historyTypes.map(
                  (t) => _filterChip(label: _capitalize(t), value: t),
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip({required String label, required String? value}) {
    final selected = _selectedHistoryFilter == value;
    final color    = value == null
        ? kHeaderBlue
        : (kTypeBadgeColor[value] ?? kHeaderBlue);

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => _selectedHistoryFilter = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding:  const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color:        selected ? color : color.withOpacity(0.10),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value != null) ...[
                Icon(kTypeIcon[value], size: 14, color: selected ? Colors.white : color),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize:   13,
                  fontWeight: FontWeight.w600,
                  color:      selected ? Colors.white : color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistorySliver(List<HistoryEntry> entries) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: _historyLoading
            ? const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator(color: kHeaderBlue)),
        )
            : entries.isEmpty
            ? _emptyState('No history yet.')
            : ListView.builder(
          shrinkWrap:  true,
          physics:     const NeverScrollableScrollPhysics(),
          itemCount:   entries.length,
          itemBuilder: (ctx, i) => _historyCard(entries[i]),
        ),
      ),
    );
  }

  Widget _historyCard(HistoryEntry entry) {
    final badgeColor = kTypeBadgeColor[entry.type] ?? kHeaderBlue;
    final icon       = kTypeIcon[entry.type]       ?? Icons.info_outline;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color:        Colors.white,
          borderRadius: BorderRadius.circular(16),
          border:       Border.all(color: badgeColor.withOpacity(0.18), width: 1.2),
          boxShadow: [
            BoxShadow(
              color:      badgeColor.withOpacity(0.07),
              blurRadius: 6,
              offset:     const Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38, height: 38,
              decoration: BoxDecoration(
                color:        badgeColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: badgeColor, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color:        badgeColor.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _capitalize(entry.type),
                          style: TextStyle(
                            fontSize:   10,
                            fontWeight: FontWeight.w700,
                            color:      badgeColor,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _formatTimestamp(entry.timestamp),
                        style: const TextStyle(fontSize: 11, color: kSubtleGrey),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    entry.title,
                    style: const TextStyle(
                      fontSize:   14,
                      fontWeight: FontWeight.w600,
                      color:      kTextDark,
                    ),
                  ),
                  if (entry.actionUid.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      'ID: ${entry.actionUid}',
                      style: const TextStyle(fontSize: 11, color: kSubtleGrey),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Center(
        child: Text(
          message,
          style: const TextStyle(color: kSubtleGrey, fontSize: 14),
        ),
      ),
    );
  }
}