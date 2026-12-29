import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_thread_page.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';

Future<bool> _ask(BuildContext context, String title, String body, String action) async =>
    await showDialog<bool>(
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
    ) ==
    true;

/// Asks, then blocks someone. True if they were blocked.
Future<bool> confirmAndBlock(
    BuildContext context, String uid, String name) async {
  final who = name.isEmpty ? 'this person' : name;
  if (!await _ask(
      context,
      'Block $who?',
      'They can\'t message you, and your chat with them is hidden. In groups you won\'t see what they write. They aren\'t told. You can unblock them from Messages.',
      'Block')) {
    return false;
  }
  var ok = true;
  try {
    await ChatService.block(uid, name);
  } catch (_) {
    ok = false;
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ok ? 'Blocked $who' : 'Couldn\'t block $who. Try again.')));
  }
  return ok;
}

/// Asks, then deletes a conversation for the signed-in user only.
Future<bool> confirmAndDeleteChat(
    BuildContext context, String chatId, String title) async {
  if (!await _ask(
      context,
      'Delete this conversation?',
      'It\'s deleted for you only; others in "$title" keep it. If someone writes again, it comes back without the old messages.',
      'Delete')) {
    return false;
  }
  try {
    await ChatService.deleteForMe(chatId);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Couldn\'t delete the conversation. Try again.')));
    }
    return false;
  }
}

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
                if ((data['inviteMessage'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('"${data['inviteMessage']}"',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 16, fontStyle: FontStyle.italic)),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final ok = await _try(
                              context,
                              () => ChatService.respond(chatId, accept: false),
                              'Couldn\'t decline the invite.');
                          if (ok && context.mounted) Navigator.pop(context);
                        },
                        icon: const Icon(Icons.close),
                        label: const Text('Decline'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        // Accepting opens the chat.
                        onPressed: () async {
                          final ok = await _try(
                              context,
                              () => ChatService.respond(chatId, accept: true),
                              'Couldn\'t accept the invite.');
                          if (!ok || !context.mounted) return;
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ChatThreadPage(chatId: chatId, title: title),
                            ),
                          );
                        },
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
                child: StreamBuilder<Map<String, String>>(
                  stream: ChatService.watchBlocked(),
                  builder: (context, blockedSnap) {
                    final blocked = blockedSnap.data ?? const {};
                    return Column(
                      children: people.map((uid) {
                        final name = (names[uid] ?? '').toString();
                        final isBlocked = blocked.containsKey(uid);
                        return _MemberTile(
                          key: ValueKey(uid),
                          uid: uid,
                          fallbackName: name,
                          isMe: uid == myUid,
                          isCreator: isGroup && uid == createdBy,
                          invited: statuses[uid] == 'pending',
                          blocked: isBlocked,
                          onToggleBlock: () => isBlocked
                              ? _try(context, () => ChatService.unblock(uid),
                                  'Couldn\'t unblock them.')
                              : confirmAndBlock(context, uid, name),
                          // Only the person who made a group can remove others.
                          onRemove: isGroup && createdBy == myUid && uid != myUid
                              ? () => _removeMember(context, uid, name)
                              : null,
                        );
                      }).toList(),
                    );
                  },
                ),
              ),
              if (myStatus == 'accepted') ...[
                const SizedBox(height: 28),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48)),
                  onPressed: () async {
                    if (await confirmAndDeleteChat(context, chatId, title) &&
                        context.mounted) {
                      _backToMessages(context);
                    }
                  },
                  icon: const Icon(Icons.delete_sweep_outlined),
                  label: const Text('Delete conversation for me'),
                ),
              ],
              if (isGroup && myStatus == 'accepted') ...[
                const SizedBox(height: 12),
                if (createdBy == myUid)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: CharityConnectTheme.errorColor,
                      side: const BorderSide(color: CharityConnectTheme.errorColor),
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () => _deleteGroup(context, chatRef, title),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete group for everyone'),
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
          {required String title,
          required String body,
          required String action}) =>
      _ask(context, title, body, action);

  /// Runs [action]; shows [failed] and returns false if it doesn't work.
  Future<bool> _try(BuildContext context, Future<void> Function() action,
      String failed) async {
    try {
      await action();
      return true;
    } catch (_) {
      if (context.mounted) _snack(context, failed);
      return false;
    }
  }

  /// Creator only: takes someone out of the group.
  Future<void> _removeMember(
      BuildContext context, String uid, String name) async {
    final who = name.isEmpty ? 'this person' : name;
    final ok = await _confirm(
      context,
      title: 'Remove $who?',
      body: 'They won\'t be able to see or write in this group anymore.',
      action: 'Remove',
    );
    if (!ok || !context.mounted) return;
    if (await _try(context, () => ChatService.removeFromGroup(chatId, uid),
            'Couldn\'t remove $who.') &&
        context.mounted) {
      _snack(context, 'Removed $who');
    }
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
  final bool blocked;
  final VoidCallback onToggleBlock;

  /// Removes them from the group; null when the user may not.
  final VoidCallback? onRemove;
  const _MemberTile({
    super.key,
    required this.blocked,
    required this.onToggleBlock,
    this.onRemove,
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
          if (blocked) 'Blocked',
        ];
        return ListTile(
          leading: VolunteerAvatar(url: user?['profileImageUrl'] as String?),
          title: Text(name.isNotEmpty ? name : (email.isNotEmpty ? email : 'Unknown')),
          subtitle: email.isNotEmpty && name.isNotEmpty ? Text(email) : null,
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tags.isNotEmpty)
                Text(tags.join(' · '),
                    style: TextStyle(
                        fontSize: 12,
                        color: invited
                            ? CharityConnectTheme.warningColor
                            : CharityConnectTheme.secondaryTextColor)),
              if (isMe)
                const SizedBox(width: 12)
              else
                PopupMenuButton<VoidCallback>(
                  tooltip: 'Options',
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    if (onRemove != null)
                      PopupMenuItem(
                          value: onRemove, child: const Text('Remove from group')),
                    PopupMenuItem(
                        value: onToggleBlock,
                        child: Text(blocked ? 'Unblock' : 'Block')),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}
