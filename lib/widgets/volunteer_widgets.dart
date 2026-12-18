import 'package:flutter/material.dart';
import 'package:rmhconnect/theme.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// Small red "Flagged" pill shown next to volunteers with a red flag.
class RedFlagBadge extends StatelessWidget {
  final bool compact;
  const RedFlagBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8, vertical: 3),
      decoration: BoxDecoration(
        color: CharityConnectTheme.errorColor.withOpacity(0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: CharityConnectTheme.errorColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.flag, size: 13, color: CharityConnectTheme.errorColor),
          if (!compact) ...[
            const SizedBox(width: 3),
            const Text('Flagged',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: CharityConnectTheme.errorColor)),
          ],
        ],
      ),
    );
  }
}

/// Grey pill showing a volunteer's ID.
class VolunteerIdChip extends StatelessWidget {
  final String id;
  const VolunteerIdChip(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    if (id.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.grey.shade200,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(id,
          style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.4,
              color: CharityConnectTheme.textColor)),
    );
  }
}

/// Circle avatar that falls back to the default person silhouette.
class VolunteerAvatar extends StatelessWidget {
  final String? url;
  final double radius;
  const VolunteerAvatar({super.key, this.url, this.radius = 22});

  @override
  Widget build(BuildContext context) =>
      PersonAvatar(imageUrl: url, radius: radius);
}
