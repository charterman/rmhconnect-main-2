import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/services/user_id_service.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/services/badge_service.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/volunteer_widgets.dart';
import 'package:rmhconnect/services/session.dart';

/// Admin-only view of one volunteer: ID, contact, hours,
/// red flag, admin notes, and (for offline profiles) signing them up for
/// events.
class VolunteerProfilePage extends StatelessWidget {
  final String uid;
  const VolunteerProfilePage({super.key, required this.uid});

  static Future<void> open(BuildContext context, String uid) {
    return Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VolunteerProfilePage(uid: uid)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      appBar: AppBar(title: const Text('Volunteer')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: VolunteerService.users.doc(uid).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final userData = snap.data!.data();
          if (userData == null) {
            return const Center(child: Text('This volunteer no longer exists.'));
          }
          // Red flags live in the admin-only adminFlags collection.
          return StreamBuilder<Map<String, dynamic>>(
            stream: VolunteerService.flagOf(uid),
            builder: (context, flagSnap) {
          final data = VolunteerService.withFlag(
              userData, flagSnap.data ?? const <String, dynamic>{});
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _Header(uid: uid, data: data),
              const SizedBox(height: 14),
              _StatsCard(data: data),
              const SizedBox(height: 14),
              _BadgesCard(uid: uid, data: data),
              const SizedBox(height: 14),
              _RedFlagCard(uid: uid, data: data),
              const SizedBox(height: 14),
              _NotesCard(uid: uid),
              if (data['isDummy'] == true) ...[
                const SizedBox(height: 14),
                _OfflineSignupCard(uid: uid, data: data),
              ],
              const SizedBox(height: 30),
            ],
          );
            },
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  const _Section({required this.title, required this.child, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> data;
  const _Header({required this.uid, required this.data});

  @override
  Widget build(BuildContext context) {
    final name = (data['name'] as String?)?.trim();
    final email = (data['email'] as String?) ?? '';
    final phone = (data['phone'] as String?) ?? '';
    final volunteerId = (data[UserIdService.field] as String?) ?? '';
    final isDummy = data['isDummy'] == true;
    final flagged = data['redFlag'] == true;

    return _Section(
      title: 'Profile',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VolunteerAvatar(url: data['profileImageUrl'] as String?, radius: 30),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name?.isNotEmpty == true ? name! : 'Unnamed',
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (volunteerId.isNotEmpty) VolunteerIdChip(volunteerId),
                    if (flagged) const RedFlagBadge(),
                    if (isDummy)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: CharityConnectTheme.accentColor
                              .withOpacity(0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text('Offline profile',
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: CharityConnectTheme.accentColor)),
                      ),
                  ],
                ),
                if (email.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SelectableText(email,
                      style: const TextStyle(
                          color: CharityConnectTheme.secondaryTextColor)),
                ],
                if (phone.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  SelectableText(phone,
                      style: const TextStyle(
                          color: CharityConnectTheme.secondaryTextColor)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  final Map<String, dynamic> data;
  const _StatsCard({required this.data});

  Widget _stat(String value, String label) => Expanded(
        child: Column(
          children: [
            Text(value,
                style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: CharityConnectTheme.primaryColor)),
            Text(label,
                style: const TextStyle(
                    color: CharityConnectTheme.secondaryTextColor)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final hours = (data['hoursVolunteered'] as num?) ?? 0;
    final shifts = (data['shiftsCompleted'] as num?)?.toInt() ?? 0;
    final next = VolunteerService.shiftMilestones
        .firstWhere((m) => m > shifts, orElse: () => 0);
    return _Section(
      title: 'Service',
      child: Column(
        children: [
          Row(children: [
            _stat(hours % 1 == 0 ? '${hours.toInt()}' : hours.toStringAsFixed(1),
                hours == 1 ? 'hour' : 'hours'),
            _stat('$shifts', shifts == 1 ? 'shift' : 'shifts'),
          ]),
          if (next > 0) ...[
            const SizedBox(height: 8),
            Text('${next - shifts} more to reach $next ${next == 1 ? 'shift' : 'shifts'}',
                style: const TextStyle(
                    fontSize: 13, color: CharityConnectTheme.secondaryTextColor)),
          ],
        ],
      ),
    );
  }
}

/// Permission badges the volunteer holds; admins can give or take them.
class _BadgesCard extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> data;
  const _BadgesCard({required this.uid, required this.data});

  Future<void> _give(BuildContext context, List<String> held) async {
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => _GiveBadgeDialog(held: held),
    );
    if (picked == null || picked.trim().isEmpty) return;
    try {
      await BadgeService.grant(uid, picked);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not give badge: $e')));
      }
    }
  }

  Future<void> _remove(BuildContext context, String badge) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove badge?'),
        content: Text('Take the "$badge" badge away from this volunteer?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await BadgeService.revoke(uid, badge);
  }

  @override
  Widget build(BuildContext context) {
    final held = BadgeService.heldBy(data);
    return _Section(
      title: 'Badges',
      trailing: TextButton.icon(
        onPressed: () => _give(context, held),
        icon: const Icon(Icons.add, size: 18),
        label: const Text('Give'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Badges let this volunteer join events that require them '
            '(for example kitchen or driving shifts).',
            style: TextStyle(
                fontSize: 13, color: CharityConnectTheme.secondaryTextColor),
          ),
          const SizedBox(height: 10),
          if (held.isEmpty)
            const Text('No badges yet.',
                style: TextStyle(color: CharityConnectTheme.secondaryTextColor))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final b in held)
                  PermissionBadgeChip(b, onRemove: () => _remove(context, b)),
              ],
            ),
        ],
      ),
    );
  }
}

/// Lets an admin pick an existing badge or type a new one.
class _GiveBadgeDialog extends StatefulWidget {
  final List<String> held;
  const _GiveBadgeDialog({required this.held});

  @override
  State<_GiveBadgeDialog> createState() => _GiveBadgeDialogState();
}

class _GiveBadgeDialogState extends State<_GiveBadgeDialog> {
  final _ctrl = TextEditingController();
  String? _selected;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final heldLower = widget.held.map((b) => b.toLowerCase()).toSet();
    return AlertDialog(
      title: const Text('Give a badge'),
      content: SingleChildScrollView(
        child: StreamBuilder<List<String>>(
          stream: BadgeService.catalog(),
          builder: (context, snap) {
            final options = (snap.data ?? const <String>[])
                .where((b) => !heldLower.contains(b.toLowerCase()))
                .toList();
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (options.isNotEmpty) ...[
                  const Text('Choose a badge'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final b in options)
                        ChoiceChip(
                          label: Text(b),
                          selected: _selected == b,
                          onSelected: (on) => setState(() {
                            _selected = on ? b : null;
                            if (on) _ctrl.clear();
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Or create a new one'),
                  const SizedBox(height: 6),
                ],
                TextField(
                  controller: _ctrl,
                  autofocus: options.isEmpty,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                      labelText: 'New badge name',
                      hintText: 'e.g. Kitchen trained'),
                  onChanged: (_) {
                    if (_selected != null) setState(() => _selected = null);
                  },
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final value = _selected ?? _ctrl.text.trim();
            if (value.isEmpty) return;
            Navigator.pop(context, value);
          },
          child: const Text('Give badge'),
        ),
      ],
    );
  }
}

class _RedFlagCard extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> data;
  const _RedFlagCard({required this.uid, required this.data});

  /// Asks for a flag reason. Returns null if cancelled.
  Future<String?> _askReason(BuildContext context,
      {required String title, required String action, String initial = ''}) async {
    final ctrl = TextEditingController(text: initial);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: 'Reason (visible to admins only)'),
        ),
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
    );
    return ok == true ? ctrl.text : null;
  }

  Future<void> _flag(BuildContext context) async {
    final reason = await _askReason(context,
        title: 'Add red flag', action: 'Flag volunteer');
    if (reason != null) {
      await VolunteerService.setRedFlag(uid, true, reason: reason);
    }
  }

  Future<void> _editReason(BuildContext context, String current) async {
    final reason = await _askReason(context,
        title: 'Edit red flag', action: 'Save', initial: current);
    if (reason != null && reason.trim() != current.trim()) {
      await VolunteerService.updateRedFlagReason(uid, reason);
    }
  }

  Future<void> _remove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove red flag?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Remove')),
        ],
      ),
    );
    if (ok == true) await VolunteerService.setRedFlag(uid, false);
  }

  @override
  Widget build(BuildContext context) {
    final flagged = data['redFlag'] == true;
    final reason = (data['redFlagReason'] as String?) ?? '';
    final flaggedByName = (data['redFlaggedByName'] as String?) ?? '';
    return _Section(
      title: 'Red flag',
      trailing: flagged ? const RedFlagBadge() : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            flagged
                ? (reason.isEmpty ? 'This volunteer is flagged.' : reason)
                : 'Flag a volunteer if other admins should be careful before approving them.',
            style: const TextStyle(color: CharityConnectTheme.secondaryTextColor),
          ),
          if (flagged && flaggedByName.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Flagged by $flaggedByName',
                style: const TextStyle(
                    fontSize: 12, color: CharityConnectTheme.secondaryTextColor)),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: flagged
                ? FutureBuilder<bool>(
                    future: VolunteerService.canManageRedFlag(data),
                    builder: (context, snap) {
                      if (snap.data != true) {
                        return const Text(
                            'Only the admin who added this flag (or a super admin) can change it.',
                            style: TextStyle(
                                fontSize: 12,
                                color: CharityConnectTheme.secondaryTextColor));
                      }
                      return Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _editReason(context, reason),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Edit'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _remove(context),
                              icon: const Icon(Icons.outlined_flag),
                              label: const Text('Remove'),
                            ),
                          ),
                        ],
                      );
                    },
                  )
                : OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        foregroundColor: CharityConnectTheme.errorColor),
                    onPressed: () => _flag(context),
                    icon: const Icon(Icons.flag),
                    label: const Text('Add red flag'),
                  ),
          ),
        ],
      ),
    );
  }
}

class _NotesCard extends StatelessWidget {
  final String uid;
  const _NotesCard({required this.uid});

  static const int _recentCount = 3;

  Future<void> _addNote(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add note'),
        content: TextField(
          controller: ctrl,
          maxLines: 4,
          autofocus: true,
          decoration:
              const InputDecoration(hintText: 'Visible to all admins'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && ctrl.text.trim().isNotEmpty) {
      await VolunteerService.addNote(uid, ctrl.text);
    }
  }

  void _showAll(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        builder: (context, scroll) =>
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: VolunteerService.notesOf(uid)
              .orderBy('createdAt', descending: true)
              .snapshots(),
          builder: (context, snap) {
            final docs = snap.data?.docs ?? [];
            return ListView(
              controller: scroll,
              padding: const EdgeInsets.all(16),
              children: [
                const Text('All admin notes',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                ...docs.map((d) => _NoteTile(uid: uid, doc: d)),
              ],
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      // Fetch one extra so we know whether to offer "See all".
      stream: VolunteerService.notesOf(uid)
          .orderBy('createdAt', descending: true)
          .limit(_recentCount + 1)
          .snapshots(),
      builder: (context, snap) {
        final docs = snap.data?.docs ?? [];
        final recent = docs.take(_recentCount).toList();
        return _Section(
          title: 'Admin notes',
          trailing: TextButton.icon(
            onPressed: () => _addNote(context),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snap.hasError)
                Text('Could not load notes: ${snap.error}',
                    style: const TextStyle(color: CharityConnectTheme.errorColor))
              else if (recent.isEmpty)
                const Text('No notes yet.',
                    style: TextStyle(color: CharityConnectTheme.secondaryTextColor))
              else
                ...recent.map((d) => _NoteTile(uid: uid, doc: d)),
              if (docs.length > _recentCount)
                TextButton(
                  onPressed: () => _showAll(context),
                  child: const Text('See all notes'),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _NoteTile extends StatelessWidget {
  final String uid;
  final QueryDocumentSnapshot<Map<String, dynamic>> doc;
  const _NoteTile({required this.uid, required this.doc});

  Future<void> _edit(BuildContext context, String current) async {
    final ctrl = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit note'),
        content: TextField(controller: ctrl, maxLines: 4, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    final text = ctrl.text.trim();
    if (ok == true && text.isNotEmpty && text != current.trim()) {
      await VolunteerService.updateNote(uid, doc.id, text);
    }
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this note?'),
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
    if (ok == true) await VolunteerService.deleteNote(uid, doc.id);
  }

  @override
  Widget build(BuildContext context) {
    final data = doc.data();
    final ts = data['createdAt'] as Timestamp?;
    final isFlag = data['isFlag'] == true;
    final text = data['text'] as String? ?? '';
    // Admins can change only their own notes; red-flag history stays as-is.
    final isMine = !isFlag &&
        data['authorUid'] != null &&
        data['authorUid'] == Session.auth.currentUser?.uid;
    final edited = data['editedAt'] != null;
    final tile = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isFlag
            ? CharityConnectTheme.errorColor.withOpacity(0.06)
            : CharityConnectTheme.backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(text, style: const TextStyle(fontSize: 14.5)),
              ),
              if (isMine)
                SizedBox(
                  height: 24,
                  width: 24,
                  child: PopupMenuButton<String>(
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    icon: const Icon(Icons.more_vert,
                        color: CharityConnectTheme.secondaryTextColor),
                    onSelected: (v) =>
                        v == 'edit' ? _edit(context, text) : _delete(context),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'delete', child: Text('Delete')),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${data['authorName'] ?? 'Admin'}'
            '${ts == null ? '' : ' · ${DateFormat('MMM d, yyyy').format(ts.toDate())}'}'
            '${edited ? ' · edited' : ''}',
            style: const TextStyle(
                fontSize: 12, color: CharityConnectTheme.secondaryTextColor),
          ),
        ],
      ),
    );
    return tile;
  }
}

/// Lets an admin put an offline volunteer on an upcoming event.
class _OfflineSignupCard extends StatelessWidget {
  final String uid;
  final Map<String, dynamic> data;
  const _OfflineSignupCard({required this.uid, required this.data});

  Future<void> _signUp(BuildContext context) async {
    final branches = await fetchPostableBranches();
    final events = <Map<String, dynamic>>[];
    for (final orgName in branches) {
      final orgId = await VolunteerService.orgIdForName(orgName);
      if (orgId == null) continue;
      final snap = await Session.db
          .collection('organizations')
          .doc(orgId)
          .collection('activities')
          .where('dateTime', isGreaterThan: Timestamp.now())
          .get();
      for (final d in snap.docs) {
        events.add({...d.data(), 'id': d.id, 'orgId': orgId, 'orgName': orgName});
      }
    }
    events.sort((a, b) => (a['dateTime'] as Timestamp)
        .compareTo(b['dateTime'] as Timestamp));
    if (!context.mounted) return;

    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      builder: (context) => SafeArea(
        child: events.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No upcoming events in your branches.'),
              )
            : ListView(
                shrinkWrap: true,
                children: [
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Choose an event',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ),
                  ...events.map((e) => ListTile(
                        title: Text(e['title'] ?? 'Event'),
                        subtitle: Text(
                            '${e['orgName']} · ${DateFormat('MMM d, h:mm a').format((e['dateTime'] as Timestamp).toDate())}'),
                        onTap: () => Navigator.pop(context, e),
                      )),
                ],
              ),
      ),
    );
    if (picked == null) return;

    try {
      await VolunteerService.addParticipantDirectly(
          orgId: picked['orgId'], eventId: picked['id'], uid: uid);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${data['name']} signed up for ${picked['title']}')));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Sign up on their behalf',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'This volunteer has no login. You can put them on events yourself.',
            style: TextStyle(color: CharityConnectTheme.secondaryTextColor),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => _signUp(context),
              icon: const Icon(Icons.event_available),
              label: const Text('Sign up for an event'),
            ),
          ),
        ],
      ),
    );
  }
}
