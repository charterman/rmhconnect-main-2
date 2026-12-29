import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/widgets/invite_dialog.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_thread_page.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/services/messaging_access.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';

class _AppUser {
  final String uid;
  final String name;
  final String email;

  /// Charities this person is an admin of.
  final List<String> adminOf;
  const _AppUser({
    required this.uid,
    required this.name,
    required this.email,
    this.adminOf = const [],
  });
}

/// Start a chat. The list only has people the signed-in user may send a
/// message request to (see [MessagingAccess]).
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
  String? _loadError;

  /// The user can message anyone (admins); otherwise the list is limited.
  bool _unrestricted = false;

  /// The user is in no branch, so they can only message branch admins.
  bool _branchless = false;
  List<_AppUser> _allUsers = [];
  List<_AppUser> _filtered = [];
  final Map<String, _AppUser> _selected = {};

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  Future<void> _loadUsers() async {
    try {
      final branches =
          (await OrgDirectory.all(refresh: true)).map((b) => b.name).toList();
      final snapshot = await Session.db.collection('users').get();
      // People the user blocked aren't offered.
      final blocked = await ChatService.watchBlocked()
          .first
          .catchError((_) => <String, String>{});
      final me = <String, dynamic>{
        for (final d in snapshot.docs)
          if (d.id == myUid) ...d.data(),
      };
      final users = [
        for (final doc in snapshot.docs)
          if (doc.id != myUid &&
              doc.data()['isDummy'] != true &&
              !blocked.containsKey(doc.id) &&
              MessagingAccess.canMessage(
                  me: me, other: doc.data(), existingBranches: branches))
            _AppUser(
              uid: doc.id,
              name: (doc.data()['name'] ?? '').toString(),
              email: (doc.data()['email'] ?? '').toString(),
              adminOf: MessagingAccess.adminBranchesOf(doc.data(), branches),
            ),
      ]
          .where((u) => u.name.isNotEmpty || u.email.isNotEmpty)
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

      if (!mounted) return;
      setState(() {
        _unrestricted = MessagingAccess.isUnrestricted(me, branches);
        _branchless = !_unrestricted &&
            MessagingAccess.branchesOf(me, branches).isEmpty;
        _allUsers = users;
        _filtered = users;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = 'Could not load people: $e';
        _loading = false;
      });
    }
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
    if (!_unrestricted &&
        !_selected.containsKey(user.uid) &&
        _selected.length >= MessagingAccess.maxGroupOthers) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'You can add up to ${MessagingAccess.maxGroupOthers} people to a new group.')));
      return;
    }
    setState(() {
      if (_selected.containsKey(user.uid)) {
        _selected.remove(user.uid);
      } else {
        _selected[user.uid] = user;
      }
    });
  }

  void _openChat(String chatId, String title) {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
          builder: (_) => ChatThreadPage(chatId: chatId, title: title)),
    );
  }

  /// Opens the chat with the one person picked, or sends an invite (with a
  /// short text) to the person or group.
  Future<void> _startChat() async {
    final me = myUid;
    if (me == null || _selected.isEmpty || _creating) return;
    setState(() => _creating = true);
    try {
      final others = {for (final u in _selected.values) u.uid: u.name};
      final group = others.length > 1;
      final first = _selected.values.first;
      final firstName = first.name.isNotEmpty ? first.name : first.email;

      String? again; // a chat they declined, to invite them to again
      if (!group) {
        final mine = await ChatService.chats
            .where('type', isEqualTo: 'direct')
            .where('participants', arrayContains: me)
            .get();
        for (final d in mine.docs) {
          if (ChatService.otherIn(d.data(), me) != first.uid) continue;
          final statuses = (d.data()['statuses'] as Map?) ?? const {};
          if (statuses[first.uid] == 'declined') {
            again = d.id;
            break;
          }
          if (statuses[me] != 'accepted') {
            await ChatService.respond(d.id, accept: true);
          }
          return _openChat(d.id, firstName);
        }
      }

      if (!mounted) return;
      final invite = await askInvite(context, to: firstName, group: group);
      if (invite == null) return;

      if (again != null) {
        await ChatService.inviteAgain(again, first.uid, invite.text);
        return _openChat(again, firstName);
      }
      final id = await ChatService.create(
        others: others,
        invite: invite.text,
        group: group,
        groupName: invite.groupName,
      );
      _openChat(
          id,
          !group
              ? firstName
              : invite.groupName.isNotEmpty
                  ? invite.groupName
                  : others.values.join(', '));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'The invite couldn\'t be sent. You may not be able to message this person.')));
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
          if (!_loading && _loadError == null && !_unrestricted)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                _branchless
                    ? 'You haven\'t joined a charity yet, so you can message charity admins only.'
                    : 'You can message people in your charities.',
                style: const TextStyle(
                    color: CharityConnectTheme.secondaryTextColor),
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
                : _loadError != null
                ? EmptyState(icon: Icons.error_outline, message: _loadError!)
                : _filtered.isEmpty
                ? const Center(child: Text('No one to message found'))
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
                  subtitle: Text(u.adminOf.isEmpty
                      ? u.email
                      : 'Admin of ${u.adminOf.join(', ')}\n${u.email}'),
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
