import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_info_page.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/widgets/emoji_wheel.dart';

/// Who sent a message: name and photo from their profile.
class _Sender {
  final String name;
  final String? photoUrl;
  const _Sender(this.name, this.photoUrl);
}

typedef _Doc = QueryDocumentSnapshot<Map<String, dynamic>>;

/// A conversation. Press and hold a message for the emoji wheel, reply,
/// copy, and (on your own messages) edit and delete.
class ChatThreadPage extends StatefulWidget {
  final String chatId;
  final String title;
  const ChatThreadPage({super.key, required this.chatId, required this.title});

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focus = FocusNode();
  final String? myUid = Session.auth.currentUser?.uid;
  bool _sending = false;

  /// Each sender's profile, loaded once per chat.
  final Map<String, Future<_Sender>> _senders = {};

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _messages =
      ChatService.messages(widget.chatId)
          .orderBy('sentAt', descending: true)
          .snapshots();

  final List<StreamSubscription> _subs = [];
  Map<String, dynamic>? _chat;
  bool _gone = false; // deleted, or the user was removed
  Map<String, String> _blocked = {};
  ChatPrefs _prefs = const ChatPrefs();

  /// The message being replied to or edited, if any.
  _Doc? _replyingTo;
  _Doc? _editing;
  String? _newestId;

  @override
  void initState() {
    super.initState();
    _subs.addAll([
      ChatService.chats.doc(widget.chatId).snapshots().listen((d) {
        if (!mounted) return;
        setState(() {
          _chat = d.data();
          _gone = _chat == null;
        });
      }, onError: (_) {
        if (mounted) setState(() => _gone = true);
      }),
      ChatService.watchBlocked().listen((b) {
        if (mounted) setState(() => _blocked = b);
      }, onError: (_) {}),
      ChatService.watchPrefs().listen((p) {
        if (mounted) setState(() => _prefs = p);
      }, onError: (_) {}),
    ]);
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  String _savedName(String uid) =>
      ((_chat?['participantNames'] as Map?)?[uid] ?? '').toString();

  Future<_Sender> _senderFor(String uid) {
    return _senders.putIfAbsent(uid, () async {
      Map<String, dynamic> data = {};
      try {
        final doc = await Session.db.collection('users').doc(uid).get();
        data = doc.data() ?? {};
      } catch (_) {}
      final name = (data['name'] ?? '').toString().trim();
      return _Sender(name, data['profileImageUrl'] as String?);
    });
  }

  String _nameOf(String uid, _Sender? sender) {
    if (uid == myUid) return 'You';
    if (sender != null && sender.name.isNotEmpty) return sender.name;
    final saved = _savedName(uid);
    return saved.isNotEmpty || sender == null ? saved : 'Unknown';
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || myUid == null || _sending) return;

    final editing = _editing;
    if (editing?.id == ChatService.inviteId && !InviteText.isValid(text)) {
      return _snack(
          'An invite needs ${InviteText.min} to ${InviteText.max} characters.');
    }
    final reply = _replyingTo;
    setState(() {
      _sending = true;
      _editing = null;
      _replyingTo = null;
    });
    _controller.clear();
    try {
      if (editing != null) {
        if (text != editing.data()['text']) {
          await ChatService.edit(widget.chatId, editing.id, text,
              newest: editing.id == _newestId);
        }
      } else {
        await ChatService.send(widget.chatId, text,
            replyTo: reply == null
                ? null
                : {
                    'id': reply.id,
                    'senderId': reply.data()['senderId'],
                    'text': _short(reply.data()['text']),
                  });
      }
    } catch (_) {
      // Give the text back so it isn't lost.
      if (mounted && _controller.text.isEmpty) {
        _controller.text = text;
        setState(() {
          _editing = editing;
          _replyingTo = reply;
        });
      }
      _snack(editing != null
          ? 'Your change couldn\'t be saved.'
          : 'Message not sent. You may no longer be able to write in this chat.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  static String _short(Object? text) {
    final t = (text ?? '').toString();
    return t.runes.length <= 100
        ? t
        : '${String.fromCharCodes(t.runes.take(100))}…';
  }

  Future<void> _openWheel(_Doc msg, Offset at) async {
    final data = msg.data();
    if (_chat == null || _gone || data['deleted'] == true) return;
    final canWrite = ChatService.composerFor(_chat!, myUid, _blocked.keys) ==
        ComposerState.open;
    final mine = data['senderId'] == myUid;
    final current = ((data['reactions'] as Map?)?[myUid])?.toString();
    HapticFeedback.mediumImpact();
    final choice = await showEmojiWheel(
      context,
      at: at,
      current: current,
      actions: [
        if (canWrite) MessageAction.reply,
        MessageAction.copy,
        if (mine) ...[MessageAction.edit, MessageAction.delete],
      ],
    );
    if (choice == null || !mounted) return;
    if (choice.emoji != null) return _react(msg, choice.emoji!);
    switch (choice.action!) {
      case MessageAction.reply:
        setState(() {
          if (_editing != null) _controller.clear();
          _editing = null;
          _replyingTo = msg;
        });
        _focus.requestFocus();
      case MessageAction.copy:
        await Clipboard.setData(
            ClipboardData(text: (data['text'] ?? '').toString()));
        _snack('Copied');
      case MessageAction.edit:
        setState(() {
          _replyingTo = null;
          _editing = msg;
          _controller.text = (data['text'] ?? '').toString();
        });
        _focus.requestFocus();
      case MessageAction.delete:
        await _delete(msg);
    }
  }

  Future<void> _react(_Doc msg, String emoji) async {
    final mine = (msg.data()['reactions'] as Map?)?[myUid];
    try {
      // Picking the same emoji again takes it off.
      await ChatService.react(
          widget.chatId, msg.id, mine == emoji ? null : emoji);
    } catch (_) {
      _snack('Couldn\'t add your reaction.');
    }
  }

  Future<void> _delete(_Doc msg) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this message?'),
        content: const Text(
            'It will be deleted for everyone in the chat. This can\'t be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: CharityConnectTheme.errorColor),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ChatService.deleteMessage(widget.chatId, msg.id,
          newest: msg.id == _newestId);
      if (mounted) {
        setState(() {
          if (_replyingTo?.id == msg.id) _replyingTo = null;
          if (_editing?.id == msg.id) {
            _editing = null;
            _controller.clear();
          }
        });
      }
    } catch (_) {
      _snack('Couldn\'t delete the message.');
    }
  }

  Future<void> _unblock(String uid) async {
    try {
      await ChatService.unblock(uid);
    } catch (_) {
      _snack('Couldn\'t unblock them. Try again.');
    }
  }

  // ── Pieces ────────────────────────────────────────────────────────────────

  String _formatTime(Timestamp? ts) {
    if (ts == null) return '';
    final dt = ts.toDate();
    final hour = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final minute = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour:$minute $period';
  }

  /// The message a reply answers. Uses the original as it is now, so an
  /// edited or deleted message isn't quoted as it used to be.
  Widget _quote(Map reply, Map<String, _Doc> byId, bool onBlue) {
    final original = byId[reply['id']]?.data();
    final uid = (reply['senderId'] ?? '').toString();
    final hidden = _blocked.containsKey(uid);
    final text = hidden
        ? 'Message hidden'
        : original?['deleted'] == true
            ? 'Message deleted'
            : _short(original?['text'] ?? reply['text']);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 5),
      decoration: BoxDecoration(
        color: onBlue ? Colors.white.withValues(alpha: 0.16) : Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border(
          left: BorderSide(
              width: 3,
              color: onBlue ? Colors.white70 : CharityConnectTheme.accentColor),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(uid == myUid ? 'You' : _savedName(uid),
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: onBlue ? Colors.white : CharityConnectTheme.accentColor)),
          Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 13, color: onBlue ? Colors.white70 : Colors.black54)),
        ],
      ),
    );
  }

  Widget _reactions(_Doc msg) {
    final counts = ChatService.reactionCounts(msg.data()['reactions']);
    if (counts.isEmpty) return const SizedBox.shrink();
    final mine = (msg.data()['reactions'] as Map?)?[myUid];
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final r in counts)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _react(msg, r.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: mine == r.key
                      ? CharityConnectTheme.primaryColor.withValues(alpha: 0.14)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: mine == r.key
                          ? CharityConnectTheme.primaryColor
                          : Colors.grey.shade300),
                ),
                child: Text(r.value > 1 ? '${r.key} ${r.value}' : r.key,
                    style: const TextStyle(fontSize: 13)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _message(_Doc msg, Map<String, _Doc> byId) {
    final data = msg.data();
    final senderId = data['senderId']?.toString() ?? '';
    final isMe = senderId == myUid;
    final maxWidth = MediaQuery.of(context).size.width * 0.68;

    if (_blocked.containsKey(senderId)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8, horizontal: 38),
        child: Text('Message from someone you blocked',
            style: TextStyle(
                fontSize: 12.5,
                fontStyle: FontStyle.italic,
                color: CharityConnectTheme.secondaryTextColor)),
      );
    }

    final deleted = data['deleted'] == true;
    final time = _formatTime(data['sentAt'] as Timestamp?);
    final bubble = GestureDetector(
      onLongPressStart: (d) => _openWheel(msg, d.globalPosition),
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: deleted
              ? Colors.transparent
              : isMe
                  ? CharityConnectTheme.primaryColor
                  : Colors.grey[200],
          border: deleted ? Border.all(color: Colors.grey.shade300) : null,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!deleted && data['replyTo'] is Map)
              _quote(data['replyTo'] as Map, byId, isMe),
            Text(
              deleted ? 'Message deleted' : (data['text'] ?? '').toString(),
              style: TextStyle(
                color: deleted
                    ? CharityConnectTheme.secondaryTextColor
                    : isMe
                        ? Colors.white
                        : Colors.black87,
                fontStyle: deleted ? FontStyle.italic : null,
                fontSize: deleted ? 14 : 16,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              [
                if (time.isNotEmpty) time,
                if (!deleted && data['editedAt'] != null) 'edited',
              ].join(' · '),
              style: TextStyle(
                color: isMe && !deleted ? Colors.white70 : Colors.black45,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );

    // Every message shows who sent it: photo beside the bubble and the
    // sender's name (or "You") above it.
    return FutureBuilder<_Sender>(
      future: _senderFor(senderId),
      builder: (context, snap) {
        final avatar = PersonAvatar(imageUrl: snap.data?.photoUrl, radius: 15);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            mainAxisAlignment:
                isMe ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!isMe) ...[avatar, const SizedBox(width: 8)],
              Column(
                crossAxisAlignment:
                    isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    padding: const EdgeInsets.only(left: 4, right: 4, bottom: 3),
                    child: Text(
                      _nameOf(senderId, snap.data),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: CharityConnectTheme.secondaryTextColor,
                      ),
                    ),
                  ),
                  bubble,
                  if (!deleted)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: _reactions(msg),
                    ),
                ],
              ),
              if (isMe) ...[const SizedBox(width: 8), avatar],
            ],
          ),
        );
      },
    );
  }

  /// "Replying to …" or "Editing message" above the text box.
  Widget _composerBanner() {
    final target = _editing ?? _replyingTo;
    if (target == null) return const SizedBox.shrink();
    final data = target.data();
    final uid = (data['senderId'] ?? '').toString();
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.only(left: 12),
      decoration: BoxDecoration(
        color: CharityConnectTheme.primaryColor.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(_editing != null ? Icons.edit_outlined : Icons.reply,
              size: 18, color: CharityConnectTheme.primaryColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _editing != null
                      ? 'Editing message'
                      : 'Replying to ${uid == myUid ? 'yourself' : _savedName(uid)}',
                  style: const TextStyle(
                      fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                Text((data['text'] ?? '').toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5,
                        color: CharityConnectTheme.secondaryTextColor)),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, size: 20),
            tooltip: 'Cancel',
            onPressed: () => setState(() {
              if (_editing != null) _controller.clear();
              _editing = null;
              _replyingTo = null;
            }),
          ),
        ],
      ),
    );
  }

  Widget _note(String text, {String? action, VoidCallback? onAction}) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: CharityConnectTheme.secondaryTextColor)),
            ),
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action)),
        ],
      );

  Widget _composer() {
    final chat = _chat;
    if (_gone) return _note('You can\'t write in this chat anymore.');
    if (chat == null) return const SizedBox(height: 48);
    final other = ChatService.otherIn(chat, myUid);
    final otherName = other == null ? '' : _savedName(other);
    final state = ChatService.composerFor(chat, myUid, _blocked.keys);
    // While waiting for an answer, the invite can still be edited.
    if (state == ComposerState.waitingForAccept && _editing == null) {
      return _note(other == null
          ? 'You can write here once someone accepts your invite.'
          : 'You can write more once ${otherName.isEmpty ? 'they accept' : '$otherName accepts'} your invite.');
    }
    switch (state) {
      case ComposerState.notAMember:
        return _note('You\'re no longer in this chat.');
      case ComposerState.alone:
        return _note('There\'s no one else in this chat.');
      case ComposerState.blockedByMe:
        return _note('You blocked ${otherName.isEmpty ? 'this person' : otherName}.',
            action: 'Unblock', onAction: () => _unblock(other!));
      case ComposerState.open:
      case ComposerState.waitingForAccept:
        break;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _composerBanner(),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focus,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(hintText: 'Type a message...'),
                onSubmitted: (_) => _submit(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              icon: Icon(_editing != null ? Icons.check : Icons.send,
                  color: CharityConnectTheme.primaryColor),
              tooltip: _editing != null ? 'Save' : 'Send',
              onPressed: _sending ? null : _submit,
            ),
          ],
        ),
      ],
    );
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
              stream: _messages,
              builder: (context, snapshot) {
                if (snapshot.hasError || _gone) {
                  return const EmptyState(
                      icon: Icons.chat_bubble_outline,
                      message: 'This chat is no longer available.');
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final all = snapshot.data!.docs;
                _newestId = all.isEmpty ? null : all.first.id;
                // Leave out what was there when the user deleted the chat.
                final docs = [
                  for (final d in all)
                    if (_prefs.shows(widget.chatId,
                        (d.data()['sentAt'] as Timestamp?)?.toDate()))
                      d,
                ];
                if (docs.isEmpty) {
                  return const Center(child: Text('No messages yet. Say hello!'));
                }
                final byId = {for (final d in docs) d.id: d};
                return ListView.builder(
                  reverse: true,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  itemCount: docs.length,
                  itemBuilder: (context, i) => KeyedSubtree(
                    key: ValueKey(docs[i].id),
                    child: _message(docs[i], byId),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: _composer(),
            ),
          ),
        ],
      ),
    );
  }
}
