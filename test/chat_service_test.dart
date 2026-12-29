import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rmhconnect/services/chat_service.dart';

void main() {
  test('invite text: more than 5 characters, under 50', () {
    expect(InviteText.isValid('12345'), isFalse);
    expect(InviteText.isValid('123456'), isTrue);
    expect(InviteText.isValid('a' * 49), isTrue);
    expect(InviteText.isValid('a' * 50), isFalse);
    expect(InviteText.isValid('  hey   '), isFalse); // spaces don't count
    expect(InviteText.isValid(' ${'a' * 49} '), isTrue);
  });

  Map<String, dynamic> direct(String other) => {
        'type': 'direct',
        'participants': ['me', 'them'],
        'participantNames': {'me': 'Me', 'them': 'Sam'},
        'statuses': {'me': 'accepted', 'them': other},
      };

  test('when you can write', () {
    ComposerState at(Map<String, dynamic> c, [List<String> b = const []]) =>
        ChatService.composerFor(c, 'me', b);
    expect(at(direct('accepted')), ComposerState.open);
    expect(at(direct('pending')), ComposerState.waitingForAccept);
    expect(at(direct('declined')), ComposerState.waitingForAccept);
    expect(at(direct('accepted'), ['them']), ComposerState.blockedByMe);
    final group = {
      'type': 'group',
      'participants': ['me', 'a', 'b'],
      'statuses': {'me': 'accepted', 'a': 'pending', 'b': 'accepted'},
    };
    expect(at(group), ComposerState.open);
    expect(at(group, ['a']), ComposerState.open); // blocking isn't leaving
    expect(at({...group, 'participants': ['a', 'b']}), ComposerState.notAMember);
    expect(at({...group, 'participants': ['me']}), ComposerState.alone);
  });

  test('blocked people: their chats and invites are hidden, groups are not', () {
    expect(ChatService.isBlockedChat(direct('accepted'), 'me', ['them']), isTrue);
    expect(ChatService.isBlockedChat(direct('accepted'), 'me', ['x']), isFalse);
    Map<String, dynamic> group(String mine) => {
          'type': 'group',
          'createdBy': 'them',
          'participants': ['me', 'them'],
          'statuses': {'me': mine, 'them': 'accepted'},
        };
    expect(ChatService.isBlockedChat(group('pending'), 'me', ['them']), isTrue);
    expect(ChatService.isBlockedChat(group('accepted'), 'me', ['them']), isFalse);
  });

  test('a deleted conversation hides old messages, not new ones', () {
    final t = DateTime(2026, 12, 29, 12);
    final prefs = ChatPrefs.from({
      'pinnedChats': ['p'],
      'hiddenChats': {'c': Timestamp.fromDate(t), 'now': null},
    }, now: t);
    expect(prefs.pinned, {'p'});
    expect(prefs.shows('c', t.subtract(const Duration(minutes: 1))), isFalse);
    expect(prefs.shows('c', t), isFalse);
    expect(prefs.shows('c', t.add(const Duration(minutes: 1))), isTrue);
    expect(prefs.shows('c', null), isTrue); // being sent right now
    expect(prefs.shows('now', t), isFalse); // just deleted
    expect(prefs.shows('other', t), isTrue);
    expect(ChatPrefs.from(null).shows('c', t), isTrue);
  });

  test('titles and reaction counts', () {
    expect(ChatService.titleOf(direct('accepted'), 'me'), 'Sam');
    final counts =
        ChatService.reactionCounts({'a': '👍', 'b': '😂', 'c': '😂'});
    expect(counts.map((e) => '${e.key}${e.value}'), ['😂2', '👍1']);
    expect(ChatService.reactionCounts(null), isEmpty);
  });
}
