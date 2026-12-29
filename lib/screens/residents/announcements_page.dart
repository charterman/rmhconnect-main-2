import 'package:flutter/material.dart';
import 'package:rmhconnect/services/announcement_service.dart';
import 'package:rmhconnect/services/session.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// A volunteer's announcements from their branches: pinned ones first
/// (pinned by an admin for everyone, or by the volunteer for themselves),
/// then the last 30 days, newest first. An announcement counts as seen as
/// soon as its card is on screen, which clears it from the tab's unread
/// count. Cards that were unseen say "New" until tapped or until the next
/// visit.
class AnnouncementsPage extends StatefulWidget {
  /// Shared feed (e.g. from the Home tabs, which also show the unread
  /// count). When null the page keeps its own.
  final AnnouncementFeed? feed;
  const AnnouncementsPage({super.key, this.feed});

  @override
  State<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends State<AnnouncementsPage> {
  AnnouncementFeed? _ownFeed;
  AnnouncementFeed get _feed => widget.feed ?? (_ownFeed ??= AnnouncementFeed());

  /// Cards already looked at on this visit, and those that were unseen.
  final Set<String> _handled = {};
  final Set<String> _newThisVisit = {};

  @override
  void dispose() {
    _ownFeed?.dispose();
    super.dispose();
  }

  void _noteSeen(FeedItem item, String? uid) {
    final key = item.main.groupKey;
    if (uid == null || !_handled.add(key)) return;
    if (!item.isReadBy(uid)) {
      _newThisVisit.add(key);
      AnnouncementService.markRead(item.paths);
    }
  }

  Future<void> _togglePin(FeedItem item) async {
    final pin = !item.pinnedByMe;
    try {
      await AnnouncementService.setPinnedForMe(item, pin);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(pin ? 'Pinned for you' : 'Unpinned'),
        duration: const Duration(seconds: 2),
      ));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not update the pin: $e')));
    }
  }

  Widget _header(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 2),
        child: Text(text,
            style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: CharityConnectTheme.secondaryTextColor)),
      );

  @override
  Widget build(BuildContext context) {
    final uid = Session.auth.currentUser?.uid;
    return ListenableBuilder(
      listenable: _feed,
      builder: (context, _) {
        if (!_feed.loaded) {
          return const Center(child: CircularProgressIndicator());
        }
        if (_feed.error != null) {
          return EmptyState(
              icon: Icons.error_outline, message: 'Error: ${_feed.error}');
        }
        final items = _feed.items;
        if (items.isEmpty) {
          return const EmptyState(
            icon: Icons.campaign_outlined,
            message: 'No announcements from your organizations yet.',
          );
        }

        final pinned = items.where((i) => i.isPinned).toList();
        final rest = items.where((i) => !i.isPinned).toList();
        final rows = <Object>[
          if (pinned.isNotEmpty) 'Pinned',
          ...pinned,
          if (pinned.isNotEmpty && rest.isNotEmpty) 'Recent',
          ...rest,
        ];

        return ListView.builder(
          padding: const EdgeInsets.only(top: 4, bottom: 16),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final row = rows[index];
            if (row is String) return _header(row);
            final item = row as FeedItem;
            _noteSeen(item, uid);
            final a = item.main;
            return AnnouncementCard(
              description: a.description,
              orgName: item.orgNames,
              postedBy: a.postedBy,
              timestamp: a.timestamp,
              edited: a.editedAt != null,
              pinnedForEveryone: item.pinnedForEveryone,
              pinnedByName: item.copies
                  .firstWhere((c) => c.pinned, orElse: () => a)
                  .pinnedByName,
              pinnedByMe: item.pinnedByMe,
              isNew: _newThisVisit.contains(a.groupKey),
              onTogglePin: () => _togglePin(item),
              onTap: _newThisVisit.contains(a.groupKey)
                  ? () => setState(() => _newThisVisit.remove(a.groupKey))
                  : null,
            );
          },
        );
      },
    );
  }
}
