import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rmhconnect/services/session.dart';

/// The short text sent with every invite to chat: more than 5 characters
/// and under 50.
class InviteText {
  InviteText._();
  static const min = 6;
  static const max = 49;

  /// Characters that count (surrounding spaces don't).
  static int lengthOf(String raw) => raw.trim().runes.length;
  static bool isValid(String raw) =>
      lengthOf(raw) >= min && lengthOf(raw) <= max;
}

/// Why the signed-in user can or can't type in a chat.
enum ComposerState { open, waitingForAccept, blockedByMe, alone, notAMember }

/// A user's own chat preferences, from their profile: chats pinned to the
/// top, and when they deleted a conversation (it comes back, without the old
/// messages, if someone writes again).
class ChatPrefs {
  final Set<String> pinned;
  final Map<String, DateTime> hiddenAt;
  const ChatPrefs({this.pinned = const {}, this.hiddenAt = const {}});

  factory ChatPrefs.from(Map<String, dynamic>? user, {DateTime? now}) {
    final hidden = user?['hiddenChats'];
    return ChatPrefs(
      pinned: {
        for (final c in (user?['pinnedChats'] as List?) ?? const []) c.toString(),
      },
      hiddenAt: {
        if (hidden is Map)
          for (final e in hidden.entries)
            // Null while the server is still filling in the time.
            e.key.toString():
                (e.value as Timestamp?)?.toDate() ?? now ?? DateTime.now(),
      },
    );
  }

  /// Whether something from [time] in chat [id] is newer than the last time
  /// the user deleted that conversation. A null time is being sent now.
  bool shows(String id, DateTime? time) {
    final hidden = hiddenAt[id];
    return hidden == null || time == null || time.isAfter(hidden);
  }
}

/// Reading and changing chats (`chats/{id}`) and their messages.
///
/// Message fields: `senderId`, `text`, `sentAt`, `replyTo` {id, senderId,
/// text}, `reactions` {uid: emoji}, `editedAt`, `deleted`. The invite's text
/// is the message with id [inviteId]. People a user blocked are in
/// `users/{uid}/blocked/{otherUid}`, which only they can read.
class ChatService {
  ChatService._();

  static const inviteId = 'invite';
  static const reactions = ['👍', '❤️', '😂', '😮', '😢', '🙏', '🎉', '🔥'];

  static String? get _uid => Session.auth.currentUser?.uid;
  static CollectionReference<Map<String, dynamic>> get chats =>
      Session.db.collection('chats');
  static CollectionReference<Map<String, dynamic>> messages(String chatId) =>
      chats.doc(chatId).collection('messages');
  static DocumentReference<Map<String, dynamic>> get _me =>
      Session.db.collection('users').doc(_uid);

  // ── Working things out ────────────────────────────────────────────────────

  static bool isDirect(Map<String, dynamic> chat) => chat['type'] != 'group';

  /// The other person in a direct chat.
  static String? otherIn(Map<String, dynamic> chat, String? me) {
    if (!isDirect(chat)) return null;
    for (final p in (chat['participants'] as List?) ?? const []) {
      if (p != me) return p.toString();
    }
    return null;
  }

  static String titleOf(Map<String, dynamic> chat, String? me) {
    if (!isDirect(chat)) return (chat['groupName'] ?? 'Group chat').toString();
    final names = (chat['participantNames'] as Map?) ?? const {};
    final name = (names[otherIn(chat, me)] ?? '').toString().trim();
    return name.isEmpty ? 'Direct message' : name;
  }

  /// A chat the user shouldn't see because they blocked the other person,
  /// or it's an invite from someone they blocked.
  static bool isBlockedChat(
      Map<String, dynamic> chat, String? me, Iterable<String> blocked) {
    if (isDirect(chat)) return blocked.contains(otherIn(chat, me));
    return (chat['statuses'] as Map?)?[me] == 'pending' &&
        blocked.contains(chat['createdBy']);
  }

  static ComposerState composerFor(
      Map<String, dynamic> chat, String? me, Iterable<String> blocked) {
    final people = [
      for (final p in (chat['participants'] as List?) ?? const []) p.toString(),
    ];
    if (me == null || !people.contains(me)) return ComposerState.notAMember;
    final others = people.where((p) => p != me).toList();
    if (others.isEmpty) return ComposerState.alone;
    if (isDirect(chat) && blocked.contains(others.first)) {
      return ComposerState.blockedByMe;
    }
    final statuses = (chat['statuses'] as Map?) ?? const {};
    return others.any((o) => statuses[o] == 'accepted')
        ? ComposerState.open
        : ComposerState.waitingForAccept;
  }

  /// How many people used each emoji, most used first.
  static List<MapEntry<String, int>> reactionCounts(Object? reactions) {
    final counts = <String, int>{};
    if (reactions is Map) {
      for (final e in reactions.values) {
        counts.update(e.toString(), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  // ── Live data ─────────────────────────────────────────────────────────────

  static Stream<ChatPrefs> watchPrefs() => _uid == null
      ? Stream.value(const ChatPrefs())
      : _me.snapshots().map((d) => ChatPrefs.from(d.data()));

  /// People the user blocked: uid → name.
  static Stream<Map<String, String>> watchBlocked() => _uid == null
      ? Stream.value(const {})
      : _me.collection('blocked').snapshots().map((s) => {
            for (final d in s.docs) d.id: (d.data()['name'] ?? '').toString(),
          });

  // ── Invites ───────────────────────────────────────────────────────────────

  /// Starts a chat and sends the invite text as its first message.
  /// [others] is uid → name.
  static Future<String> create({
    required Map<String, String> others,
    required String invite,
    String groupName = '',
    bool group = false,
  }) async {
    final me = _uid!;
    final myName = ((await _me.get()).data()?['name'] ?? '').toString();
    final text = invite.trim();
    final chat = chats.doc();
    final batch = Session.db.batch();
    batch.set(chat, {
      'type': group ? 'group' : 'direct',
      if (group)
        'groupName': groupName.trim().isNotEmpty
            ? groupName.trim()
            : others.values.join(', '),
      'participants': [me, ...others.keys],
      'participantNames': {me: myName, ...others},
      'statuses': {me: 'accepted', for (final o in others.keys) o: 'pending'},
      'createdBy': me,
      'createdAt': FieldValue.serverTimestamp(),
      'inviteMessage': text,
      ..._last(inviteId, text, me),
    });
    batch.set(messages(chat.id).doc(inviteId), {
      'senderId': me,
      'text': text,
      'sentAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
    return chat.id;
  }

  /// Invites someone who declined again, with a new invite text.
  static Future<void> inviteAgain(
      String chatId, String other, String invite) async {
    final me = _uid!;
    final text = invite.trim();
    final batch = Session.db.batch();
    batch.update(chats.doc(chatId), {
      'statuses.$me': 'accepted',
      'statuses.$other': 'pending',
      'inviteMessage': text,
      ..._last(inviteId, text, me),
    });
    batch.set(messages(chatId).doc(inviteId), {
      'senderId': me,
      'text': text,
      'sentAt': FieldValue.serverTimestamp(),
    });
    await batch.commit();
  }

  static Future<void> respond(String chatId, {required bool accept}) =>
      chats.doc(chatId).update(
          {'statuses.$_uid': accept ? 'accepted' : 'declined'});

  // ── Messages ──────────────────────────────────────────────────────────────

  static Map<String, dynamic> _last(String id, String text, String sender) => {
        'lastMessage': text,
        'lastMessageId': id,
        'lastMessageAt': FieldValue.serverTimestamp(),
        'lastMessageSenderId': sender,
      };

  static Future<void> send(String chatId, String text,
      {Map<String, dynamic>? replyTo}) async {
    final me = _uid!;
    final msg = messages(chatId).doc();
    final batch = Session.db.batch();
    batch.set(msg, {
      'senderId': me,
      'text': text,
      'sentAt': FieldValue.serverTimestamp(),
      if (replyTo != null) 'replyTo': replyTo,
    });
    batch.update(chats.doc(chatId), _last(msg.id, text, me));
    await batch.commit();
  }

  /// Changes one of the user's own messages. [newest] also updates the
  /// preview in the chat list.
  static Future<void> edit(String chatId, String messageId, String text,
      {required bool newest}) async {
    final batch = Session.db.batch();
    batch.update(messages(chatId).doc(messageId), {
      'text': text,
      'editedAt': FieldValue.serverTimestamp(),
    });
    if (newest) batch.update(chats.doc(chatId), {'lastMessage': text});
    await batch.commit();
  }

  /// Deletes one of the user's own messages for everyone. A "Message
  /// deleted" note stays in its place.
  static Future<void> deleteMessage(String chatId, String messageId,
      {required bool newest}) async {
    final batch = Session.db.batch();
    batch.update(messages(chatId).doc(messageId), {
      'text': '',
      'deleted': true,
      'reactions': FieldValue.delete(),
      'replyTo': FieldValue.delete(),
    });
    if (newest) {
      batch.update(chats.doc(chatId), {'lastMessage': 'Message deleted'});
    }
    await batch.commit();
  }

  /// Sets the user's reaction, or clears it with null.
  static Future<void> react(String chatId, String messageId, String? emoji) =>
      messages(chatId)
          .doc(messageId)
          .update({'reactions.$_uid': emoji ?? FieldValue.delete()});

  // ── Conversations ─────────────────────────────────────────────────────────

  static Future<void> setPinned(String chatId, bool pinned) => _me.update({
        'pinnedChats': pinned
            ? FieldValue.arrayUnion([chatId])
            : FieldValue.arrayRemove([chatId]),
      });

  /// Deletes the conversation for the signed-in user only.
  static Future<void> deleteForMe(String chatId) => _me.update({
        'hiddenChats.$chatId': FieldValue.serverTimestamp(),
        'pinnedChats': FieldValue.arrayRemove([chatId]),
      });

  static Future<void> block(String uid, String name) =>
      _me.collection('blocked').doc(uid).set({
        'name': name,
        'blockedAt': FieldValue.serverTimestamp(),
      });

  static Future<void> unblock(String uid) =>
      _me.collection('blocked').doc(uid).delete();

  /// Group creator only: takes someone out of the group.
  static Future<void> removeFromGroup(String chatId, String uid) =>
      chats.doc(chatId).update({
        'participants': FieldValue.arrayRemove([uid]),
        'statuses.$uid': FieldValue.delete(),
      });
}
