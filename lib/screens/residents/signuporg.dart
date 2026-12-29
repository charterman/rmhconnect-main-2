import 'package:flutter/material.dart';

import '../../theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';
import 'package:rmhconnect/screens/residents/charity_application_page.dart';
import 'package:rmhconnect/services/live_events.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/services/org_directory.dart';

class Signuporg extends StatefulWidget {
  final String photor;
  final String namee;
  final String linfo;
  const Signuporg({super.key, required this.photor, required this.namee, required this.linfo});

  @override
  State<Signuporg> createState() => _SignuporgState();
}



class _SignuporgState extends State<Signuporg> {
  /// The charity, looked up by name, and the user's standing with it.
  late final Future<Branch?> _branch = OrgDirectory.byName(widget.namee);
  // The button and the note both listen.
  late final Stream<MyApplication?> _mine = shareReplay(Stream.fromFuture(_branch)
      .asyncExpand((b) => b == null
          ? Stream<MyApplication?>.value(null)
          : MembershipService.watchMine(b)));

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _apply() async {
    final branch = await _branch;
    if (branch == null || !mounted) return;
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => CharityApplicationPage(branch: branch)),
    );
    if (sent == true) {
      _snack('Application sent! You\'ll see ${branch.name}\'s events once staff approve it.');
    }
  }

  Future<void> _leave() async {
    final branch = await _branch;
    if (branch == null || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Leave ${branch.name}?'),
        content: const Text(
            'You\'ll stop seeing its events and announcements. To come back you\'ll need to apply again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await MembershipService.leave(branch);
      _snack('You left ${branch.name}');
    } catch (e) {
      _snack('Could not leave: $e');
    }
  }

  Widget _actionButton(MyApplication? mine) {
    final status = mine?.status;
    final member = status == ApplicationStatus.approved;
    final pending = status == ApplicationStatus.pending;
    final label = member ? 'Leave' : pending ? 'Pending review' : 'Apply';
    return ElevatedButton(
      onPressed: pending ? null : (member ? _leave : _apply),
      style: ElevatedButton.styleFrom(
        backgroundColor: member ? Colors.white : CharityConnectTheme.primaryColor,
        foregroundColor: member ? CharityConnectTheme.primaryColor : Colors.white,
        side: member ? const BorderSide(color: CharityConnectTheme.primaryColor) : null,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
      ),
      child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
    );
  }

  Widget _statusNote(MyApplication? mine) {
    String? text;
    var color = CharityConnectTheme.secondaryTextColor;
    switch (mine?.status) {
      case ApplicationStatus.pending:
        text = 'Your application is waiting for staff to review it. You\'ll see events and announcements once you\'re approved.';
      case ApplicationStatus.denied:
        text = 'Your last application wasn\'t approved'
            '${mine!.note.isNotEmpty ? ': "${mine.note}"' : '.'} You can apply again.';
        color = CharityConnectTheme.errorColor;
      case ApplicationStatus.approved:
        text = null;
      default:
        text = 'Volunteers are reviewed by staff before they can see events. Tap Apply to start. Volunteering with a group? Ask your organization\'s leader to add you instead.';
    }
    if (text == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(text, style: TextStyle(color: color, height: 1.35)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CharityConnectTheme.backgroundColor,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            backgroundColor: CharityConnectTheme.primaryColor,
            pinned: true,
            expandedHeight: 220,
            leading: const ImageBackButton(),
            flexibleSpace: FlexibleSpaceBar(
              background: widget.photor.isEmpty
                  ? cardImageHeader()
                  : Image.network(widget.photor,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => cardImageHeader()),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          widget.namee,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: CharityConnectTheme.textColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      StreamBuilder<MyApplication?>(
                        stream: _mine,
                        builder: (context, snap) => _actionButton(snap.data),
                      ),
                    ],
                  ),
                  StreamBuilder<MyApplication?>(
                    stream: _mine,
                    builder: (context, snap) => _statusNote(snap.data),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'About',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: CharityConnectTheme.textColor),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.linfo,
                    style: const TextStyle(fontSize: 14.5, color: CharityConnectTheme.secondaryTextColor, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
