import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/membership_service.dart';
import 'package:rmhconnect/theme.dart';

/// Asks for an optional reason when declining. Returns null if cancelled.
Future<String?> askDeclineReason(BuildContext context, String who) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Decline $who?'),
      content: TextField(
        controller: c,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Reason (optional, they will see it)',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: CharityConnectTheme.errorColor),
          onPressed: () => Navigator.pop(context, c.text),
          child: const Text('Decline'),
        ),
      ],
    ),
  ).whenComplete(c.dispose);
}

/// Shows a verification photo full screen.
void showPhoto(BuildContext context, ImageProvider image, String name) {
  showDialog(
    context: context,
    builder: (context) => Dialog(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InteractiveViewer(child: Image(image: image, fit: BoxFit.contain)),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    ),
  );
}

/// The verification photo of an application or membership ([data] has a
/// `photoId`, or an older `photoUrl`) as a round avatar; tap to enlarge. If
/// it can't be loaded it says so; tapping tries again and shows why.
class VerificationPhoto extends StatefulWidget {
  final Map<String, dynamic> data;
  final double radius;

  /// Replaces [MembershipService.loadPhoto] in tests.
  final Future<Uint8List> Function(String id)? loader;
  const VerificationPhoto(
      {super.key, required this.data, this.radius = 34, this.loader});

  @override
  State<VerificationPhoto> createState() => _VerificationPhotoState();
}

class _VerificationPhotoState extends State<VerificationPhoto> {
  ImageProvider? _image;
  Object? _error;
  bool _loading = false;
  int _request = 0;

  String get _id => (widget.data['photoId'] ?? '').toString();
  String get _url => (widget.data['photoUrl'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(VerificationPhoto old) {
    super.didUpdateWidget(old);
    if (old.data['photoId'] != widget.data['photoId'] ||
        old.data['photoUrl'] != widget.data['photoUrl'] ||
        old.data['submittedAt'] != widget.data['submittedAt']) {
      _load();
    }
  }

  Future<void> _load({bool explain = false}) async {
    final request = ++_request;
    _image = _id.isEmpty && _url.isNotEmpty ? NetworkImage(_url) : null;
    _error = null;
    _loading = _id.isNotEmpty;
    if (!_loading) return;
    if (explain) setState(() {});
    try {
      final submitted = widget.data['submittedAt'];
      final bytes = await (widget.loader?.call(_id) ??
          MembershipService.loadPhoto(_id,
              version: submitted is Timestamp
                  ? submitted.millisecondsSinceEpoch
                  : null));
      if (!mounted || request != _request) return;
      setState(() {
        _image = MemoryImage(bytes);
        _loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      _failed(e);
      if (explain) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Couldn\'t load the photo: '
                '${e is StateError ? e.message : e}')));
      }
    }
  }

  void _failed(Object e) => setState(() {
        _image = null;
        _error = e;
        _loading = false;
      });

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final name = (widget.data['fullName'] ?? '').toString();
    return GestureDetector(
      onTap: image != null
          ? () => showPhoto(context, image, name)
          : _error != null
              ? () => _load(explain: true)
              : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: widget.radius,
            backgroundColor: Colors.grey.shade200,
            foregroundImage: image,
            onForegroundImageError: image == null
                ? null
                : (e, _) {
                    if (mounted) _failed(e);
                  },
            child: _loading
                ? SizedBox(
                    width: widget.radius * 0.7,
                    height: widget.radius * 0.7,
                    child: const CircularProgressIndicator(strokeWidth: 2))
                : Icon(_error != null ? Icons.refresh : Icons.person,
                    color: Colors.grey, size: widget.radius),
          ),
          if (_error != null)
            const Padding(
              padding: EdgeInsets.only(top: 3),
              child: Text('Tap to retry',
                  style: TextStyle(
                      fontSize: 10.5, color: CharityConnectTheme.errorColor)),
            ),
        ],
      ),
    );
  }
}

/// A pending application for staff or leaders to review: the live photo,
/// the person's details, and Approve / Decline.
class ApplicationCard extends StatelessWidget {
  final Map<String, dynamic> data;

  /// Shown above the name, e.g. the charity or organization applied to.
  final String? heading;

  /// Shown under the heading, e.g. what a new organization does.
  final String? about;
  final VoidCallback onApprove;
  final VoidCallback onDecline;

  const ApplicationCard({
    super.key,
    required this.data,
    this.heading,
    this.about,
    required this.onApprove,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    final name = (data['fullName'] ?? 'Applicant').toString();
    final hasPhoto = (data['photoId'] ?? data['photoUrl'] ?? '').toString().isNotEmpty;
    final dob = (data['dateOfBirth'] as Timestamp?)?.toDate();
    final submitted = (data['submittedAt'] as Timestamp?)?.toDate();
    final age = dob == null ? null : MembershipService.ageOn(dob);

    final rows = <(IconData, String)>[
      if (dob != null)
        (Icons.cake_outlined,
            '${DateFormat.yMMMd().format(dob)} (age $age${age! < MembershipService.adultAge ? ', minor' : ''})'),
      if ((data['zip'] ?? '').toString().isNotEmpty) (Icons.place_outlined, 'Zip ${data['zip']}'),
      if ((data['email'] ?? '').toString().isNotEmpty) (Icons.email_outlined, data['email'].toString()),
      if ((data['phone'] ?? '').toString().isNotEmpty) (Icons.phone_outlined, data['phone'].toString()),
      if ((data['guardianName'] ?? '').toString().isNotEmpty)
        (Icons.family_restroom, 'Guardian: ${data['guardianName']} · ${data['guardianPhone'] ?? ''}'),
      if ((data['emergencyName'] ?? '').toString().isNotEmpty)
        (Icons.emergency_outlined, 'Emergency: ${data['emergencyName']} · ${data['emergencyPhone'] ?? ''}'),
      if ((data['volunteerId'] ?? '').toString().isNotEmpty) (Icons.badge_outlined, data['volunteerId'].toString()),
    ];
    final reason = (data['reason'] ?? '').toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (heading != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(heading!,
                    style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: CharityConnectTheme.primaryColor)),
              ),
            if ((about ?? '').isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(about!, style: const TextStyle(height: 1.35)),
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                VerificationPhoto(data: data),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      if (submitted != null)
                        Text('Applied ${DateFormat.yMMMd().add_jm().format(submitted)}',
                            style: const TextStyle(
                                fontSize: 12, color: CharityConnectTheme.secondaryTextColor)),
                      const SizedBox(height: 6),
                      for (final (icon, text) in rows)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(icon, size: 15, color: CharityConnectTheme.secondaryTextColor),
                              const SizedBox(width: 6),
                              Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            if (reason.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('"$reason"',
                    style: const TextStyle(fontStyle: FontStyle.italic, height: 1.35)),
              ),
            if (hasPhoto)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text('Tap the photo to see it full size.',
                    style: TextStyle(fontSize: 11.5, color: CharityConnectTheme.secondaryTextColor)),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onDecline,
                    icon: const Icon(Icons.close),
                    label: const Text('Decline'),
                    style: OutlinedButton.styleFrom(foregroundColor: CharityConnectTheme.errorColor),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: onApprove,
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
