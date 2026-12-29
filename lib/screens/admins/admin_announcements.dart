import 'package:flutter/material.dart';
import 'package:rmhconnect/constants.dart';
import 'package:rmhconnect/screens/admins/create_post_sheet.dart';
import 'package:rmhconnect/services/announcement_service.dart';
import 'package:rmhconnect/services/org_directory.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

typedef _Member = ({String uid, String name});

/// A branch's announcements for its admins: pinned first, then newest.
/// Admins can pin one for everyone in the branch, edit, delete, and see
/// which members have seen each one.
class AdminAnnouncements extends StatefulWidget {
  final String orgName;

  /// The branch's document ID; looked up from [orgName] when not given.
  final String? orgId;

  const AdminAnnouncements({super.key, required this.orgName, this.orgId});

  @override
  State<AdminAnnouncements> createState() => _AdminAnnouncementsState();
}

class _AdminAnnouncementsState extends State<AdminAnnouncements> {
  late final Future<String?> _orgId = widget.orgId != null
      ? Future.value(widget.orgId)
      : OrgDirectory.idForName(widget.orgName);

  late final Stream<List<Announcement>> _announcements =
      Stream.fromFuture(_orgId).asyncExpand((id) => id == null
          ? Stream<List<Announcement>>.error(
              'No branch called "${widget.orgName}" was found.')
          : AnnouncementService.watchBranch(id, widget.orgName));

  /// Members who can read announcements, for "Seen by X of Y".
  late Future<List<_Member>> _members =
      AnnouncementService.membersOf(widget.orgName);

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      _snack(done);
    } catch (e) {
      _snack('Something went wrong: $e');
    }
  }

  Future<void> _togglePin(Announcement a) => _run(
        () => AnnouncementService.setPinnedForEveryone(a, !a.pinned),
        a.pinned ? 'Unpinned' : 'Pinned for everyone in ${widget.orgName}',
      );

  Future<void> _edit(Announcement a) async {
    final controller = TextEditingController(text: a.description);
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit announcement'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          ElevatedButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (text == null) return;
    if (text.trim().isEmpty) return _snack("An announcement can't be empty.");
    if (text.trim() == a.description) return;
    await _run(() => AnnouncementService.edit(a, text), 'Announcement updated');
  }

  Future<void> _delete(Announcement a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this announcement?'),
        content: Text(
            'It will be removed for everyone in ${widget.orgName}. This can\'t be undone.'),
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
    if (ok == true) {
      await _run(() => AnnouncementService.delete(a), 'Announcement deleted');
    }
  }

  void _showSeenBy(Announcement a, List<_Member> members) {
    final seen = members.where((m) => a.isReadBy(m.uid)).toList();
    final notYet = members.where((m) => !a.isReadBy(m.uid)).toList();
    Widget section(String title, List<_Member> people, IconData icon, Color color) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
              child: Text('$title (${people.length})',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (people.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Nobody',
                    style: TextStyle(color: CharityConnectTheme.secondaryTextColor)),
              ),
            for (final m in people)
              ListTile(
                dense: true,
                leading: Icon(icon, color: color, size: 20),
                title: Text(m.name),
              ),
          ],
        );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        maxChildSize: 0.9,
        builder: (context, scroll) => ListView(
          controller: scroll,
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 0),
              child: Text('Who has seen this',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            section('Seen', seen, Icons.check_circle, Colors.green),
            section('Not seen yet', notYet, Icons.schedule,
                CharityConnectTheme.secondaryTextColor),
          ],
        ),
      ),
    );
  }

  Widget _menu(Announcement a) => PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert,
            size: 20, color: CharityConnectTheme.secondaryTextColor),
        padding: EdgeInsets.zero,
        onSelected: (v) {
          if (v == 'pin') _togglePin(a);
          if (v == 'edit') _edit(a);
          if (v == 'delete') _delete(a);
        },
        itemBuilder: (context) => [
          PopupMenuItem(
            value: 'pin',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(a.pinned ? Icons.push_pin_outlined : Icons.push_pin),
              title: Text(a.pinned ? 'Unpin for everyone' : 'Pin for everyone'),
            ),
          ),
          const PopupMenuItem(
            value: 'edit',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.edit_outlined),
              title: Text('Edit'),
            ),
          ),
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: CharityConnectTheme.errorColor),
              title: Text('Delete', style: TextStyle(color: CharityConnectTheme.errorColor)),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: backgroundColor,
        foregroundColor: Colors.white,
        title: Text(widget.orgName, style: titling),
        centerTitle: true,
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),
          Text("Announcements", style: mytextmed),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 2, 24, 4),
            child: Text(
              'Pinned announcements stay at the top of every member\'s feed.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: CharityConnectTheme.secondaryTextColor),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<_Member>>(
              future: _members,
              builder: (context, membersSnap) {
                final members = membersSnap.data;
                return StreamBuilder<List<Announcement>>(
                  stream: _announcements,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return EmptyState(
                          icon: Icons.error_outline,
                          message: '${snapshot.error}');
                    }
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final list = snapshot.data!;
                    if (list.isEmpty) {
                      return const EmptyState(
                        icon: Icons.campaign_outlined,
                        message: 'No announcements yet. Tap + to post one.',
                      );
                    }
                    return RefreshIndicator(
                      onRefresh: () async {
                        setState(() => _members =
                            AnnouncementService.membersOf(widget.orgName));
                        await _members;
                      },
                      child: ListView.builder(
                        padding: const EdgeInsets.only(top: 4, bottom: 88),
                        itemCount: list.length,
                        itemBuilder: (context, index) {
                          final a = list[index];
                          String seenBy;
                          if (members == null) {
                            seenBy = membersSnap.hasError
                                ? 'Couldn\'t load who has seen this'
                                : 'Seen by …';
                          } else if (members.isEmpty) {
                            seenBy = 'No members in this branch yet';
                          } else {
                            final n = members.where((m) => a.isReadBy(m.uid)).length;
                            seenBy = 'Seen by $n of ${members.length} '
                                '${members.length == 1 ? 'member' : 'members'}';
                          }
                          return AnnouncementCard(
                            description: a.description,
                            postedBy: a.postedBy,
                            timestamp: a.timestamp,
                            edited: a.editedAt != null,
                            pinnedForEveryone: a.pinned,
                            pinnedByName: a.pinnedByName,
                            seenBy: seenBy,
                            onSeenByTap: members == null || members.isEmpty
                                ? null
                                : () => _showSeenBy(a, members),
                            menu: _menu(a),
                          );
                        },
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: backgroundColor,
        onPressed: () => showCreatePostSheet(
          context,
          initialOrgName: widget.orgName,
          initialType: PostType.announcement,
        ),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }
}
