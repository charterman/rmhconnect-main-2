import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
// ignore: implementation_imports, depend_on_referenced_packages
import 'package:cloud_firestore_platform_interface/src/method_channel/utils/firestore_message_codec.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/widgets/application_card.dart';
import 'package:rmhconnect/widgets/emoji_wheel.dart';
import 'package:rmhconnect/widgets/invite_dialog.dart';

final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

void main() {
  Future<BuildContext> pump(WidgetTester t, {Widget? body}) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return body ?? const SizedBox.expand();
      })),
    ));
    return ctx;
  }

  testWidgets('every emoji on the wheel can be tapped, even near an edge',
      (t) async {
    final ctx = await pump(t);
    for (final at in [Offset.zero, const Offset(400, 300), const Offset(800, 600)]) {
      for (final e in ChatService.reactions) {
        final f = showEmojiWheel(ctx, at: at, actions: MessageAction.values);
        await t.pumpAndSettle();
        await t.tap(find.text(e));
        await t.pumpAndSettle();
        expect((await f)?.emoji, e);
      }
    }
  });

  testWidgets('wheel actions, and tapping outside cancels', (t) async {
    final ctx = await pump(t);
    var f = showEmojiWheel(ctx,
        at: const Offset(400, 300), actions: [MessageAction.reply]);
    await t.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    await t.tap(find.text('Reply'));
    await t.pumpAndSettle();
    expect((await f)?.action, MessageAction.reply);
    f = showEmojiWheel(ctx, at: const Offset(400, 300), actions: []);
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(await f, isNull);
  });

  testWidgets('an invite needs a valid text before it can be sent', (t) async {
    final ctx = await pump(t);
    final f = askInvite(ctx, to: 'Sam');
    await t.pumpAndSettle();
    bool canSend() =>
        t.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled;
    await t.enterText(find.byType(TextField), 'hello');
    await t.pump();
    expect(canSend(), isFalse);
    await t.enterText(find.byType(TextField), 'a' * 50);
    await t.pump();
    expect(canSend(), isFalse);
    await t.enterText(find.byType(TextField), ' Hi, can I help? ');
    await t.pump();
    expect(canSend(), isTrue);
    await t.tap(find.text('Send invite'));
    await t.pumpAndSettle();
    expect((await f)?.text, 'Hi, can I help?');
  });

  testWidgets('application photo shows after passing through the database codec',
      (t) async {
    const codec = FirestoreMessageCodec();
    final sent = codec.encodeMessage({'image': Blob(Uint8List.fromList(_png))});
    final got = (codec.decodeMessage(sent) as Map)['image'] as Blob;
    await t.runAsync(() async {
      await pump(t,
          body: VerificationPhoto(
              data: const {'photoId': 'x', 'fullName': 'Sam'},
              loader: (_) async => got.bytes));
      await Future.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    final avatar = t.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect((avatar.foregroundImage as MemoryImage).bytes, _png);
    expect(find.text('Tap to retry'), findsNothing);
  });

  testWidgets('a photo that fails says so, and tapping tries again', (t) async {
    var calls = 0;
    await pump(t,
        body: VerificationPhoto(
            data: const {'photoId': 'x'},
            loader: (_) async {
              calls++;
              throw StateError('No photo was saved with this application.');
            }));
    await t.pumpAndSettle();
    await t.tap(find.text('Tap to retry'));
    await t.pump();
    await t.pump();
    expect(calls, 2);
    expect(find.textContaining('No photo was saved'), findsOneWidget);
  });
}
