import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_info_page.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// Who sent a message: name and photo from their profile.
class _Sender {
  final String name;
  final String? photoUrl;
  const _Sender(this.name, this.photoUrl);
}

class ChatThreadPage extends StatefulWidget {
  final String chatId;
  final String title;
  const ChatThreadPage({super.key, required this.chatId, required this.title});

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final TextEditingController _controller = TextEditingController();
  final String? myUid = Session.auth.currentUser?.uid;
  bool _sending = false;

  /// Each sender's profile, loaded once per chat.
  final Map<String, Future<_Sender>> _senders = {};

  /// Names saved on the chat itself, used until (or if) a profile loads.
  Map<String, dynamic> _chatNames = {};

  @override
  void initState() {
    super.initState();
    _chatRef.get().then((doc) {
      final names = doc.data()?['participantNames'];
      if (names is Map && mounted) {
        setState(() => _chatNames = Map<String, dynamic>.from(names));
      }
    }).catchError((_) {});
  }

  Future<_Sender> _senderFor(String uid) {
    return _senders.putIfAbsent(uid, () async {
      try {
        final doc = await Session.db.collection('users').doc(uid).get();
        final data = doc.data() ?? {};
        final name = (data['name'] as String?)?.trim();
        return _Sender(
          name?.isNotEmpty == true ? name! : (_chatNames[uid]?.toString() ?? 'Unknown'),
          data['profileImageUrl'] as String?,
        );
      } catch (_) {
        return _Sender(_chatNames[uid]?.toString() ?? 'Unknown', null);
      }
    });
  }

  /// Sender's photo, or the default silhouette while it loads.
  Widget _avatar(String uid) {
    return FutureBuilder<_Sender>(
      future: _senderFor(uid),
      builder: (context, snap) =>
          PersonAvatar(imageUrl: snap.data?.photoUrl, radius: 15),
    );
  }

  Widget _senderName(String uid, {bool isMe = false}) {
    return FutureBuilder<_Sender>(
      future: _senderFor(uid),
      builder: (context, snap) => Container(
        // Same width limit as the bubble, so long names can't run off screen.
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.68,
        ),
        padding: const EdgeInsets.only(left: 4, right: 4, bottom: 3),
        child: Text(
          isMe ? 'You' : (snap.data?.name ?? _chatNames[uid]?.toString() ?? ''),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: CharityConnectTheme.secondaryTextColor,
          ),
        ),
      ),
    );
  }

  DocumentReference<Map<String, dynamic>> get _chatRef =>
      Session.db.collection('chats').doc(widget.chatId);

  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty || myUid == null || _sending) return;

    setState(() => _sending = true);
    _controller.clear();

    try {
      await _chatRef.collection('messages').add({
        'senderId': myUid,
        'text': text,
        'sentAt': FieldValue.serverTimestamp(),
      });

      await _chatRef.update({
        'lastMessage': text,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': myUid,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Message not sent. This chat may have been deleted.')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _formatTime(Timestamp? ts) {
    if (ts == null) return '';
    final dt = ts.toDate();
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        title: GestureDetector(
          onTap: () => ChatInfoPage.open(context, widget.chatId),
          child: Text(widget.title, style: titling.copyWith(fontSize: 22)),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.info_outline, color: Colors.white),
            tooltip: 'Chat info',
            onPressed: () => ChatInfoPage.open(context, widget.chatId),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _chatRef
                  .collection('messages')
                  .orderBy('sentAt', descending: true)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = snapshot.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Center(child: Text('No messages yet. Say hello!'));
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final data = docs[index].data();
                    final senderId = data['senderId']?.toString() ?? '';
                    final isMe = senderId == myUid;
                    // Every message shows who sent it: photo beside the
                    // bubble and the sender's name (or "You") above it.
                    final bubble = Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width * 0.68,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: isMe
                            ? CharityConnectTheme.primaryColor
                            : Colors.grey[200],
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            data['text']?.toString() ?? '',
                            style: TextStyle(
                              color: isMe ? Colors.white : Colors.black87,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _formatTime(data['sentAt'] as Timestamp?),
                            style: TextStyle(
                              color: isMe ? Colors.white70 : Colors.black45,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    );

                    final avatarSlot = SizedBox(
                      width: 30,
                      child: _avatar(senderId),
                    );

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        mainAxisAlignment:
                            isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!isMe) ...[avatarSlot, const SizedBox(width: 8)],
                          Column(
                            crossAxisAlignment: isMe
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _senderName(senderId, isMe: isMe),
                              bubble,
                            ],
                          ),
                          if (isMe) ...[const SizedBox(width: 8), avatarSlot],
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Type a message...',
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.send, color: CharityConnectTheme.primaryColor),
                    onPressed: _sending ? null : _sendMessage,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
