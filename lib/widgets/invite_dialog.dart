import 'package:flutter/material.dart';
import 'package:rmhconnect/services/chat_service.dart';

/// Asks for the short text sent with an invite to chat (more than 5
/// characters, under 50) and, for a group, its name. Null if cancelled.
Future<({String text, String groupName})?> askInvite(
  BuildContext context, {
  required String to,
  bool group = false,
}) =>
    showDialog<({String text, String groupName})>(
      context: context,
      builder: (_) => _InviteDialog(to: to, group: group),
    );

class _InviteDialog extends StatefulWidget {
  final String to;
  final bool group;
  const _InviteDialog({required this.to, required this.group});

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _text = TextEditingController();
  final _name = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = InviteText.lengthOf(_text.text);
    final valid = InviteText.isValid(_text.text);
    void send() {
      if (!valid) return;
      Navigator.pop(
          context, (text: _text.text.trim(), groupName: _name.text.trim()));
    }

    return AlertDialog(
      title: Text(widget.group ? 'Invite to a group' : 'Invite ${widget.to}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.group) ...[
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration:
                    const InputDecoration(labelText: 'Group name (optional)'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _text,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => send(),
              decoration: InputDecoration(
                labelText: 'Say why you\'re writing',
                counterText: '$length/${InviteText.max}',
                errorText: length > InviteText.max
                    ? 'Keep it to ${InviteText.max} characters'
                    : null,
                helperText: length < InviteText.min
                    ? 'At least ${InviteText.min} characters'
                    : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
            onPressed: valid ? send : null, child: const Text('Send invite')),
      ],
    );
  }
}
