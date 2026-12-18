import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';

/// Details of a chat: the group's name and members (or, for a direct
/// message, the other person). If the signed-in user has only been invited,
/// it also offers Accept / Decline.
class ChatInfoPage extends StatelessWidget {
  final String chatId;
  const ChatInfoPage({super.key, required this.chatId});

  static Future<void> open(BuildContext context, String chatId) =>
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ChatInfoPage(chatId: chatId)),
      );

  @override
  Widget build(BuildContext context) {
    final myUid = Session.auth.currentUser?.uid;
    final chatRef = Session.db.collection('chats').doc(chatId);

    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        foregroundColor: Colors.white,
        title: Text('Chat info', style: titling.copyWith(fontSize: 22)),
        centerTitle: true,
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: chatRef.snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snap.data!.data();
          if (data == null) {
            return const Center(child: Text('This chat no longer exists.'));
          }

          final isGroup = data['type'] == 'group';
          final names = Map<String, dynamic>.from(data['participantNames'] ?? {});
          final statuses = Map<String, dynamic>.from(data['statuses'] ?? {});
          final createdBy = data['createdBy'] as String?;
          final createdAt = data['createdAt'] as Timestamp?;
          final myStatus = statuses[myUid];

          // Members first, then people still invited; declined people are
          // not in the chat, so they are left out.
          final people = List<String>.from(data['participants'] ?? [])
              .where((uid) => statuses[uid] != 'declined')
              .toList()
            ..sort((a, b) {
              int rank(String u) => statuses[u] == 'accepted' ? 0 : 1;
              final r = rank(a).compareTo(rank(b));
              if (r != 0) return r;
              return (names[a] ?? '').toString().toLowerCase().compareTo(
                  (names[b] ?? '').toString().toLowerCase());
            });
          final memberCount =
              people.where((u) => statuses[u] == 'accepted').length;

          final otherUid = people.firstWhere((u) => u != myUid,
              orElse: () => '');
          final title = isGroup
              ? (data['groupName'] ?? 'Group chat').toString()
              : ((names[otherUid] ?? '').toString().isNotEmpty
                  ? names[otherUid].toString()
                  : 'Direct message');

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: CircleAvatar(
                  radius: 40,
                  backgroundColor:
                      CharityConnectTheme.primaryColor.withOpacity(0.15),
                  child: Icon(isGroup ? Icons.groups : Icons.person,
                      size: 40, color: CharityConnectTheme.primaryColor),
                ),
              ),
              const SizedBox(height: 12),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                [
                  if (isGroup)
                    '$memberCount ${memberCount == 1 ? 'member' : 'members'}',
                  if (isGroup && createdBy != null && names[createdBy] != null)
                    'Created by ${createdBy == myUid ? 'you' : names[createdBy]}',
                  if (createdAt != null)
                    DateFormat('MMM d, yyyy').format(createdAt.toDate()),
                ].join(' · '),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: CharityConnectTheme.secondaryTextColor),
              ),
              if (myStatus == 'pending') ...[
                const SizedBox(height: 16),
                Text(
                  isGroup
                      ? 'You have been invited to this group.'
                      : '$title wants to message you.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          await chatRef.update({'statuses.$myUid': 'declined'});
                          if (context.mounted) Navigator.pop(context);
                        },
                        icon: const Icon(Icons.close),
                        label: const Text('Decline'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () =>
                            chatRef.update({'statuses.$myUid': 'accepted'}),
                        icon: const Icon(Icons.check),
                        label: const Text('Accept'),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              Text(isGroup ? 'Members' : 'People',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: people
                      .map((uid) => _MemberTile(
                            uid: uid,
                            fallbackName: (names[uid] ?? '').toString(),
                            isMe: uid == myUid,
                            isCreator: isGroup && uid == createdBy,
                            invited: statuses[uid] == 'pending',
                          ))
                      .toList(),
                ),
              ),
              if (isGroup && myStatus == 'accepted') ...[
                const SizedBox(height: 28),
                if (createdBy == myUid)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CharityConnectTheme.errorColor,
                      side: const BorderSide(color: CharityConnectTheme.errorColor),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () => _deleteGroup(context, chatRef, title),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete group chat'),
                  )
                else
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CharityConnectTheme.errorColor,
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () => _leaveGroup(context, chatRef, title, myUid),
                    icon: const Icon(Icons.logout),
                    label: const Text('Leave group'),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  /// Back to the Messages list (closes this page and the chat under it).
  void _backToMessages(BuildContext context) =>
      Navigator.of(context).popUntil((route) => route.isFirst);

  void _snack(BuildContext context, String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  Future<bool> _confirm(BuildContext context,
      {required String title, required String body, required String action}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: CharityConnectTheme.errorColor),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// Creator only: deletes every message, then the chat, for everyone.
  Future<void> _deleteGroup(BuildContext context,
      DocumentReference<Map<String, dynamic>> chatRef, String title) async {
    final ok = await _confirm(
      context,
      title: 'Delete "$title"?',
      body: 'This deletes the group and all of its messages for everyone. It can\'t be undone.',
      action: 'Delete',
    );
    if (!ok || !context.mounted) return;
    try {
      // Firestore doesn't delete a document's messages with it, so remove
      // them first, in batches of up to 400.
      while (true) {
        final page = await chatRef.collection('messages').limit(400).get();
        if (page.docs.isEmpty) break;
        final batch = Session.db.batch();
        for (final d in page.docs) {
          batch.delete(d.reference);
        }
        await batch.commit();
      }
      await chatRef.delete();
      if (!context.mounted) return;
      _snack(context, 'Deleted "$title"');
      _backToMessages(context);
    } catch (e) {
      if (context.mounted) _snack(context, 'Could not delete the group: $e');
    }
  }

  /// Members: removes the signed-in user from the group.
  Future<void> _leaveGroup(BuildContext context,
      DocumentReference<Map<String, dynamic>> chatRef, String title, String? myUid) async {
    if (myUid == null) return;
    final ok = await _confirm(
      context,
      title: 'Leave "$title"?',
      body: 'You will stop getting its messages, and it will disappear from your chat list.',
      action: 'Leave',
    );
    if (!ok || !context.mounted) return;
    try {
      await chatRef.update({
        'participants': FieldValue.arrayRemove([myUid]),
        'statuses.$myUid': FieldValue.delete(),
      });
      if (!context.mounted) return;
      _snack(context, 'You left "$title"');
      _backToMessages(context);
    } catch (e) {
      if (context.mounted) _snack(context, 'Could not leave the group: $e');
    }
  }
}

class _MemberTile extends StatelessWidget {
  final String uid;
  final String fallbackName;
  final bool isMe;
  final bool isCreator;
  final bool invited;
  const _MemberTile({
    required this.uid,
    required this.fallbackName,
    required this.isMe,
    required this.isCreator,
    required this.invited,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: Session.db.collection('users').doc(uid).get(),
      builder: (context, snap) {
        final user = snap.data?.data();
        final name = ((user?['name'] as String?)?.trim().isNotEmpty == true
                ? user!['name'] as String
                : fallbackName)
            .trim();
        final email = (user?['email'] as String?) ?? '';
        final tags = [
          if (isMe) 'You',
          if (isCreator) 'Creator',
          if (invited) 'Invited',
        ];
        return ListTile(
          leading: VolunteerAvatar(url: user?['profileImageUrl'] as String?),
          title: Text(name.isNotEmpty ? name : (email.isNotEmpty ? email : 'Unknown')),
          subtitle: email.isNotEmpty && name.isNotEmpty ? Text(email) : null,
          trailing: tags.isEmpty
              ? null
              : Text(tags.join(' · '),
                  style: TextStyle(
                      fontSize: 12,
                      color: invited
                          ? CharityConnectTheme.warningColor
                          : CharityConnectTheme.secondaryTextColor)),
        );
      },
    );
  }
}
