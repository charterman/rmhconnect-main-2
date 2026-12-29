import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:rmhconnect/services/chat_service.dart';
import 'package:rmhconnect/theme.dart';

/// Something to do with a message.
enum MessageAction { reply, copy, edit, delete }

/// What was picked: an emoji, or an action.
typedef MessageChoice = ({String? emoji, MessageAction? action});

/// Opens a wheel of emoji around [at] (where the message was pressed), with
/// [actions] below it. Null if dismissed.
Future<MessageChoice?> showEmojiWheel(
  BuildContext context, {
  required Offset at,
  required List<MessageAction> actions,
  String? current,
}) =>
    showGeneralDialog<MessageChoice>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, _) =>
          _EmojiWheel(at: at, actions: actions, current: current),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: child,
      ),
    );

class _EmojiWheel extends StatelessWidget {
  static const size = 232.0;
  static const _button = 50.0;
  static const _actionsHeight = 68.0;

  final Offset at;
  final List<MessageAction> actions;
  final String? current;
  const _EmojiWheel({required this.at, required this.actions, this.current});

  static (IconData, String) _look(MessageAction a) => switch (a) {
        MessageAction.reply => (Icons.reply, 'Reply'),
        MessageAction.copy => (Icons.copy, 'Copy'),
        MessageAction.edit => (Icons.edit_outlined, 'Edit'),
        MessageAction.delete => (Icons.delete_outline, 'Delete'),
      };

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.of(context).size;
    final safe = MediaQuery.of(context).padding;
    const height = size + 12 + _actionsHeight;
    // Centred on the press, but always fully on screen.
    double fit(double wanted, double low, double high) =>
        wanted.clamp(low, math.max(low, high)).toDouble();
    final left = fit(at.dx - size / 2, 12, screen.width - size - 12);
    final top = fit(at.dy - size / 2, safe.top + 12,
        screen.height - safe.bottom - height - 12);

    void pick({String? emoji, MessageAction? action}) =>
        Navigator.pop(context, (emoji: emoji, action: action));

    const emoji = ChatService.reactions;
    const radius = (size - _button) / 2 - 8;

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: size,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.3, end: 1),
                  duration: const Duration(milliseconds: 260),
                  curve: Curves.easeOutBack,
                  builder: (context, t, _) => Container(
                    width: size,
                    height: size,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Colors.black26, blurRadius: 18)],
                    ),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close,
                              color: CharityConnectTheme.secondaryTextColor),
                          onPressed: () => Navigator.pop(context),
                        ),
                        for (var i = 0; i < emoji.length; i++)
                          Transform.translate(
                            offset: Offset.fromDirection(
                                -math.pi / 2 + i * 2 * math.pi / emoji.length,
                                radius * t),
                            child: Semantics(
                              button: true,
                              label: 'React with ${emoji[i]}',
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => pick(emoji: emoji[i]),
                                child: Container(
                                  width: _button,
                                  height: _button,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: current == emoji[i]
                                        ? CharityConnectTheme.primaryColor
                                            .withValues(alpha: 0.15)
                                        : null,
                                  ),
                                  child: Text(emoji[i],
                                      style: const TextStyle(fontSize: 27)),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: _actionsHeight,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 12),
                    ],
                  ),
                  child: Row(
                    children: [
                      for (final a in actions)
                        Expanded(
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => pick(action: a),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(_look(a).$1,
                                    size: 22,
                                    color: a == MessageAction.delete
                                        ? CharityConnectTheme.errorColor
                                        : CharityConnectTheme.primaryColor),
                                const SizedBox(height: 3),
                                Text(_look(a).$2,
                                    style: const TextStyle(fontSize: 12)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
