import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_info_page.dart';
import 'package:rmhconnect/screens/messages/chat_thread_page.dart';
import 'package:rmhconnect/screens/messages/new_message_page.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';

class MessagesTab extends StatelessWidget {
  const MessagesTab({super.key});

  String _titleFor(Map<String, dynamic> data, String myUid) {
    if (data['type'] == 'group') {
      return (data['groupName'] ?? 'Group Chat').toString();
    }
    final names = Map<String, dynamic>.from(data['participantNames'] ?? {});
    final otherEntry = names.entries.firstWhere(
          (e) => e.key != myUid,
      orElse: () => const MapEntry('', ''),
    );
    final name = otherEntry.value.toString();
    return name.isNotEmpty ? name : 'Direct Message';
  }

  @override
  Widget build(BuildContext context) {
    final myUid = Session.auth.currentUser?.uid;

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: backgroundColor,
        title: Text('Messages', style: titling),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: 'New Message',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (context) => const NewMessagePage()),
              );
            },
          ),
        ],
      ),
      body: myUid == null
          ? const Center(child: Text('Please log in.'))
          : StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: Session.db
            .collection('chats')
            .where('participants', arrayContains: myUid)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snapshot.data?.docs ?? [];

          final invitations = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
          final activeChats = <QueryDocumentSnapshot<Map<String, dynamic>>>[];

          for (final doc in docs) {
            final statuses = Map<String, dynamic>.from(doc.data()['statuses'] ?? {});
            final myStatus = statuses[myUid];
            if (myStatus == 'pending') {
              invitations.add(doc);
            } else if (myStatus == 'accepted') {
              activeChats.add(doc);
            }
          }

          activeChats.sort((a, b) {
            final aTs = a.data()['lastMessageAt'] as Timestamp?;
            final bTs = b.data()['lastMessageAt'] as Timestamp?;
            if (aTs == null && bTs == null) return 0;
            if (aTs == null) return 1;
            if (bTs == null) return -1;
            return bTs.compareTo(aTs);
          });

          if (invitations.isEmpty && activeChats.isEmpty) {
            return const Center(
              child: Text('No messages yet. Tap + to start a conversation.'),
            );
          }

          return ListView(
            children: [
              if (invitations.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text('Invitations', style: mytextmed),
                ),
                ...invitations.map((doc) {
                  final data = doc.data();
                  final title = _titleFor(data, myUid);
                  final isGroup = data['type'] == 'group';
                  final names = Map<String, dynamic>.from(data['participantNames'] ?? {});
                  final inviter = (names[data['createdBy']] ?? '').toString();
                  final count = List.from(data['participants'] ?? []).length;
                  return Card(
                    margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: ListTile(
                      onTap: () => ChatInfoPage.open(context, doc.id),
                      leading: CircleAvatar(
                        backgroundColor: CharityConnectTheme.primaryColor.withOpacity(0.15),
                        child: Icon(
                          data['type'] == 'group' ? Icons.groups : Icons.person,
                          color: CharityConnectTheme.primaryColor,
                        ),
                      ),
                      title: Text(title),
                      subtitle: Text(isGroup
                          ? '${inviter.isNotEmpty ? '$inviter invited you' : 'Group invite'} · $count people · tap for details'
                          : 'wants to message you · tap for details'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.check_circle, color: Colors.green),
                            onPressed: () {
                              doc.reference.update({'statuses.$myUid': 'accepted'});
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.cancel, color: Colors.red),
                            onPressed: () {
                              doc.reference.update({'statuses.$myUid': 'declined'});
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                }),
                const Divider(height: 24),
              ],
              if (activeChats.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Text('Chats', style: mytextmed),
                ),
              ...activeChats.map((doc) {
                final data = doc.data();
                final title = _titleFor(data, myUid);
                final lastMessage = (data['lastMessage'] ?? '').toString();
                // Who sent the latest message: "You" or their first name.
                final lastSenderId = data['lastMessageSenderId']?.toString();
                final chatNames = Map<String, dynamic>.from(data['participantNames'] ?? {});
                final lastSenderName = (chatNames[lastSenderId] ?? '').toString().trim();
                final senderPrefix = lastSenderId == null || lastMessage.isEmpty
                    ? ''
                    : lastSenderId == myUid
                        ? 'You: '
                        : lastSenderName.isNotEmpty
                            ? '${lastSenderName.split(' ').first}: '
                            : '';
                return ListTile(
                  leading: GestureDetector(
                    onTap: () => ChatInfoPage.open(context, doc.id),
                    child: CircleAvatar(
                      backgroundColor: CharityConnectTheme.primaryColor.withOpacity(0.15),
                      child: Icon(
                        data['type'] == 'group' ? Icons.groups : Icons.person,
                        color: CharityConnectTheme.primaryColor,
                      ),
                    ),
                  ),
                  title: Text(title),
                  subtitle: Text(
                    lastMessage.isNotEmpty ? '$senderPrefix$lastMessage' : 'Say hello!',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ChatThreadPage(
                          chatId: doc.id,
                          title: title,
                        ),
                      ),
                    );
                  },
                );
              }),
            ],
          );
        },
      ),
    );
  }
}
