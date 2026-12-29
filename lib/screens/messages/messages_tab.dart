import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/messages/chat_info_page.dart';
import 'package:rmhconnect/screens/messages/chat_thread_page.dart';
import 'package:rmhconnect/screens/messages/new_message_page.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

typedef _Chat = QueryDocumentSnapshot<Map<String, dynamic>>;

/// The user's invitations and chats, pinned chats first. Each chat's ⋮ menu
/// (or a long press) pins it, deletes it, or blocks the other person.
class MessagesTab extends StatefulWidget {
  const MessagesTab({super.key});

  @override
  State<MessagesTab> createState() => _MessagesTabState();
}

class _MessagesTabState extends State<MessagesTab> {
  final String? myUid = Session.auth.currentUser?.uid;
  final List<StreamSubscription> _subs = [];

  List<_Chat>? _chats;
  Object? _error;
  Map<String, String> _blocked = {};
  ChatPrefs _prefs = const ChatPrefs();

  /// Kept between rebuilds so an open menu survives a new message arriving.
  final Map<String, GlobalKey<PopupMenuButtonState<VoidCallback>>> _menuKeys = {};

  @override
  void initState() {
    super.initState();
    if (myUid == null) return;
    _subs.addAll([
      ChatService.chats
          .where('participants', arrayContains: myUid)
          .snapshots()
          .listen((s) {
        if (mounted) setState(() => _chats = s.docs);
      }, onError: (Object e) {
        if (mounted) setState(() => _error = e);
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
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String failed) async {
    try {
      await action();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  void _open(String id, String title) => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => ChatThreadPage(chatId: id, title: title)),
      );

  /// Accepting an invitation opens the chat straight away.
  Future<void> _accept(String id, String title) => _run(() async {
        await ChatService.respond(id, accept: true);
        if (mounted) _open(id, title);
      }, 'Couldn\'t accept the invite. Try again.');

  void _showBlocked() => showModalBottomSheet(
        context: context,
        builder: (context) => SafeArea(
          child: StreamBuilder<Map<String, String>>(
            stream: ChatService.watchBlocked(),
            builder: (context, snap) {
              final people = (snap.data ?? const {}).entries.toList();
              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                    child: Text('Blocked people',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  if (people.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: Text('You haven\'t blocked anyone.'),
                    ),
                  for (final p in people)
                    ListTile(
                      leading: const PersonAvatar(radius: 18),
                      title: Text(p.value.isEmpty ? 'Unknown' : p.value),
                      trailing: TextButton(
                        onPressed: () => _run(() => ChatService.unblock(p.key),
                            'Couldn\'t unblock them. Try again.'),
                        child: const Text('Unblock'),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      );

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(text, style: mytextmed),
      );

  Widget _icon(Map<String, dynamic> data) => CircleAvatar(
        backgroundColor: CharityConnectTheme.primaryColor.withValues(alpha: 0.15),
        child: Icon(ChatService.isDirect(data) ? Icons.person : Icons.groups,
            color: CharityConnectTheme.primaryColor),
      );

  Widget _invitation(_Chat doc) {
    final data = doc.data();
    final title = ChatService.titleOf(data, myUid);
    final names = (data['participantNames'] as Map?) ?? const {};
    final inviter = (names[data['createdBy']] ?? '').toString();
    final count = ((data['participants'] as List?) ?? const []).length;
    final text = (data['inviteMessage'] ?? '').toString();
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: ListTile(
        onTap: () => ChatInfoPage.open(context, doc.id),
        leading: _icon(data),
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (text.isNotEmpty)
              Text('"$text"',
                  style: const TextStyle(
                      fontStyle: FontStyle.italic,
                      color: CharityConnectTheme.textColor)),
            Text(ChatService.isDirect(data)
                ? 'wants to message you · tap for details'
                : '${inviter.isNotEmpty ? '$inviter invited you' : 'Group invite'} · $count people · tap for details'),
          ],
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Accept',
              icon: const Icon(Icons.check_circle, color: Colors.green),
              onPressed: () => _accept(doc.id, title),
            ),
            IconButton(
              tooltip: 'Decline',
              icon: const Icon(Icons.cancel, color: Colors.red),
              onPressed: () => _run(
                  () => ChatService.respond(doc.id, accept: false),
                  'Couldn\'t decline the invite. Try again.'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chat(_Chat doc) {
    final data = doc.data();
    final title = ChatService.titleOf(data, myUid);
    final pinned = _prefs.pinned.contains(doc.id);
    final other = ChatService.otherIn(data, myUid);

    // The latest message and who sent it: "You" or their first name.
    final last = (data['lastMessage'] ?? '').toString();
    final sender = data['lastMessageSenderId']?.toString();
    final senderName =
        (((data['participantNames'] as Map?) ?? const {})[sender] ?? '')
            .toString()
            .trim();
    final preview = last.isEmpty
        ? 'Say hello!'
        : _blocked.containsKey(sender)
            ? 'Message from someone you blocked'
            : sender == myUid
                ? 'You: $last'
                : senderName.isEmpty
                    ? last
                    : '${senderName.split(' ').first}: $last';

    final menuKey = _menuKeys.putIfAbsent(doc.id, GlobalKey.new);
    return ListTile(
      key: ValueKey(doc.id),
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: GestureDetector(
        onTap: () => ChatInfoPage.open(context, doc.id),
        child: _icon(data),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pinned)
            const Icon(Icons.push_pin,
                size: 17, color: CharityConnectTheme.accentColor),
          PopupMenuButton<VoidCallback>(
            key: menuKey,
            tooltip: 'Chat options',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => _run(
                    () => ChatService.setPinned(doc.id, !pinned),
                    'Couldn\'t change the pin. Try again.'),
                child: Text(pinned ? 'Unpin' : 'Pin to top'),
              ),
              PopupMenuItem(
                value: () => confirmAndDeleteChat(context, doc.id, title),
                child: const Text('Delete conversation'),
              ),
              if (other != null)
                PopupMenuItem(
                  value: () => confirmAndBlock(context, other, title),
                  child: const Text('Block'),
                ),
            ],
          ),
        ],
      ),
      onTap: () => _open(doc.id, title),
      onLongPress: () => menuKey.currentState?.showButtonMenu(),
    );
  }

  Widget _body() {
    if (myUid == null) return const Center(child: Text('Please log in.'));
    if (_chats == null) {
      return _error != null
          ? EmptyState(
              icon: Icons.error_outline,
              message: 'Could not load your chats: $_error')
          : const Center(child: CircularProgressIndicator());
    }

    final invitations = <_Chat>[];
    final active = <_Chat>[];
    for (final doc in _chats!) {
      final data = doc.data();
      if (ChatService.isBlockedChat(data, myUid, _blocked.keys)) continue;
      final status = (data['statuses'] as Map?)?[myUid];
      if (status == 'pending') {
        invitations.add(doc);
      } else if (status == 'accepted' &&
          _prefs.shows(
              doc.id, (data['lastMessageAt'] as Timestamp?)?.toDate())) {
        active.add(doc);
      }
    }
    if (invitations.isEmpty && active.isEmpty) {
      return const Center(
          child: Text('No messages yet. Tap + to start a conversation.'));
    }

    // Newest first; one still being sent has no time yet and goes on top.
    int time(_Chat d) =>
        (d.data()['lastMessageAt'] as Timestamp?)?.millisecondsSinceEpoch ??
        1 << 52;
    active.sort((a, b) => time(b).compareTo(time(a)));
    final pinned = active.where((d) => _prefs.pinned.contains(d.id)).toList();
    final rest = active.where((d) => !_prefs.pinned.contains(d.id)).toList();

    return ListView(
      children: [
        if (invitations.isNotEmpty) ...[
          _heading('Invitations'),
          ...invitations.map(_invitation),
          const Divider(height: 24),
        ],
        if (pinned.isNotEmpty) ...[_heading('Pinned'), ...pinned.map(_chat)],
        if (rest.isNotEmpty) ...[_heading('Chats'), ...rest.map(_chat)],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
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
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const NewMessagePage()),
            ),
          ),
          PopupMenuButton<VoidCallback>(
            tooltip: 'More',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                  value: _showBlocked, child: const Text('Blocked people')),
            ],
          ),
        ],
      ),
      body: _body(),
    );
  }
}
