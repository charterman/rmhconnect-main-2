import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_thread_page.dart';
import 'package:rmhconnect/services/session.dart';

class _AppUser {
  final String uid;
  final String name;
  final String email;
  const _AppUser({required this.uid, required this.name, required this.email});
}

class NewMessagePage extends StatefulWidget {
  const NewMessagePage({super.key});

  @override
  State<NewMessagePage> createState() => _NewMessagePageState();
}

class _NewMessagePageState extends State<NewMessagePage> {
  final TextEditingController _searchController = TextEditingController();
  final String? myUid = Session.auth.currentUser?.uid;

  bool _loading = true;
  bool _creating = false;
  List<_AppUser> _allUsers = [];
  List<_AppUser> _filtered = [];
  final Map<String, _AppUser> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    final snapshot = await Session.db.collection('users').get();
    final users = snapshot.docs
        .where((doc) => doc.id != myUid && doc.data()['isDummy'] != true)
        .map((doc) {
      final data = doc.data();
      return _AppUser(
        uid: doc.id,
        name: (data['name'] ?? '').toString(),
        email: (data['email'] ?? '').toString(),
      );
    })
        .where((u) => u.name.isNotEmpty || u.email.isNotEmpty)
        .toList();

    users.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    if (!mounted) return;
    setState(() {
      _allUsers = users;
      _filtered = users;
      _loading = false;
    });
  }

  void _onSearchChanged(String query) {
    final q = query.trim().toLowerCase();
    setState(() {
      _filtered = q.isEmpty
          ? _allUsers
          : _allUsers
          .where((u) =>
      u.name.toLowerCase().contains(q) ||
          u.email.toLowerCase().contains(q))
          .toList();
    });
  }

  void _toggleSelected(_AppUser user) {
    setState(() {
      if (_selected.containsKey(user.uid)) {
        _selected.remove(user.uid);
      } else {
        _selected[user.uid] = user;
      }
    });
  }

  Future<String?> _promptGroupName() async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Name your group'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(hintText: 'Group name (optional)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: const Text('Skip'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  Future<void> _startChat() async {
    if (myUid == null || _selected.isEmpty || _creating) return;
    setState(() => _creating = true);

    try {
      final myDoc = await Session.db
          .collection('users')
          .doc(myUid)
          .get();
      final myName = (myDoc.data()?['name'] ?? '').toString();

      final isGroup = _selected.length > 1;
      final firestore = Session.db;

      if (!isGroup) {
        final other = _selected.values.first;
        final existing = await firestore
            .collection('chats')
            .where('type', isEqualTo: 'direct')
            .where('participants', arrayContains: myUid)
            .get();

        DocumentReference<Map<String, dynamic>>? existingRef;
        for (final doc in existing.docs) {
          final participants =
          List<String>.from(doc.data()['participants'] ?? []);
          if (participants.length == 2 && participants.contains(other.uid)) {
            existingRef = doc.reference;
            break;
          }
        }

        if (existingRef != null) {
          final data = (await existingRef.get()).data() ?? {};
          final statuses = Map<String, dynamic>.from(data['statuses'] ?? {});
          statuses[myUid!] = 'accepted';
          if (statuses[other.uid] == 'declined') {
            statuses[other.uid] = 'pending';
          }
          await existingRef.update({'statuses': statuses});

          if (mounted) {
            Navigator.pop(context);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => ChatThreadPage(
                  chatId: existingRef!.id,
                  title: other.name.isNotEmpty ? other.name : other.email,
                ),
              ),
            );
          }
          return;
        }

        final docRef = await firestore.collection('chats').add({
          'type': 'direct',
          'participants': [myUid, other.uid],
          'participantNames': {
            myUid!: myName,
            other.uid: other.name,
          },
          'statuses': {
            myUid!: 'accepted',
            other.uid: 'pending',
          },
          'createdBy': myUid,
          'createdAt': FieldValue.serverTimestamp(),
          'lastMessage': '',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'lastMessageSenderId': null,
        });

        if (mounted) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ChatThreadPage(
                chatId: docRef.id,
                title: other.name.isNotEmpty ? other.name : other.email,
              ),
            ),
          );
        }
      } else {
        final groupName = await _promptGroupName();
        if (groupName == null) {
          setState(() => _creating = false);
          return;
        }

        final participants = [myUid!, ..._selected.keys];
        final participantNames = <String, String>{myUid!: myName};
        final statuses = <String, String>{myUid!: 'accepted'};
        for (final u in _selected.values) {
          participantNames[u.uid] = u.name;
          statuses[u.uid] = 'pending';
        }

        final displayName = groupName.isNotEmpty
            ? groupName
            : _selected.values.map((u) => u.name).join(', ');

        final docRef = await firestore.collection('chats').add({
          'type': 'group',
          'groupName': displayName,
          'participants': participants,
          'participantNames': participantNames,
          'statuses': statuses,
          'createdBy': myUid,
          'createdAt': FieldValue.serverTimestamp(),
          'lastMessage': '',
          'lastMessageAt': FieldValue.serverTimestamp(),
          'lastMessageSenderId': null,
        });

        if (mounted) {
          Navigator.pop(context);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ChatThreadPage(
                chatId: docRef.id,
                title: displayName,
              ),
            ),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: Text('New Message', style: titling.copyWith(fontSize: 22)),
        centerTitle: true,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by name or email',
              ),
            ),
          ),
          if (_selected.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16.0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 8,
                  children: _selected.values
                      .map((u) => Chip(
                    label: Text(u.name.isNotEmpty ? u.name : u.email),
                    onDeleted: () => _toggleSelected(u),
                  ))
                      .toList(),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _filtered.isEmpty
                ? const Center(child: Text('No users found'))
                : ListView.builder(
              itemCount: _filtered.length,
              itemBuilder: (context, index) {
                final u = _filtered[index];
                final isSelected = _selected.containsKey(u.uid);
                return CheckboxListTile(
                  value: isSelected,
                  onChanged: (_) => _toggleSelected(u),
                  secondary: const PersonAvatar(radius: 20),
                  title: Text(u.name.isNotEmpty ? u.name : 'Unnamed User'),
                  subtitle: Text(u.email),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _selected.isEmpty || _creating ? null : _startChat,
                child: _creating
                    ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
                    : Text(_selected.length > 1
                    ? 'Start Group Chat (${_selected.length})'
                    : 'Start Chat'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
