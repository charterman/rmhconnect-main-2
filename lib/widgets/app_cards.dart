import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:rmhconnect/services/volunteer_service.dart';
import 'package:rmhconnect/theme.dart';

/// Shared, reference-inspired presentational widgets: rounded image-header
/// cards with a badge pill and icon+text metadata rows, plus pill filter
/// chips. Every screen in the app should build its lists out of these
/// instead of ad-hoc Card/ListTile combos, so the visual language stays
/// consistent while using [CharityConnectTheme]'s existing palette.

class _CardShell extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;

  const _CardShell({required this.child, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Material(
        color: CharityConnectTheme.cardColor,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        elevation: 0,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.grey.shade200),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: InkWell(onTap: onTap, child: child),
        ),
      ),
    );
  }
}

class CardBadge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const CardBadge({super.key, required this.label, required this.color, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: Colors.white),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Up to two capital letters for a name, from its first and last word so
/// branches of the same organization stay distinct:
/// "Family House – Downtown" -> "FD", "testBranch" -> "TB",
/// "Meals from the Heart" -> "MH" (small words skipped), "Supercuts" -> "S".
String initialsOf(String name) {
  const skip = {'of', 'the', 'and', 'for', 'from', 'a', 'an', 'at', 'in', 'on'};
  final words = name
      .trim()
      // split camelCase ("testBranch" -> "test Branch")
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .split(RegExp(r'[\s_\-]+'))
      .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w))
      .toList();
  final main = words.where((w) => !skip.contains(w.toLowerCase())).toList();
  final use = main.isNotEmpty ? main : words;
  if (use.isEmpty) return '';
  final picked = use.length == 1 ? [use.first] : [use.first, use.last];
  return picked.map((w) => w.characters.first.toUpperCase()).join();
}

Widget _cardImageHeader({
  String? imageUrl,
  IconData fallbackIcon = Icons.groups,
  String? fallbackText,
}) {
  Widget placeholder() => _gradientPlaceholder(fallbackIcon, text: fallbackText);
  if (HeaderImage.isUsable(imageUrl)) {
    return Image.network(
      imageUrl!,
      height: 140,
      width: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stack) => placeholder(),
    );
  }
  return placeholder();
}

/// Full-size header picture for a page's app bar. Falls back to the brand
/// gradient when there is no picture, the link is not a web address, or it
/// fails to load (instead of Flutter's red error box).
class HeaderImage extends StatelessWidget {
  final String? url;
  final IconData fallbackIcon;
  /// Shown instead of [fallbackIcon] when there is no picture, e.g. a
  /// branch's initials (see [initialsOf]).
  final String? fallbackText;
  const HeaderImage(
      {super.key, this.url, this.fallbackIcon = Icons.groups, this.fallbackText});

  static bool isUsable(String? url) =>
      url != null && (url.startsWith('http://') || url.startsWith('https://'));

  @override
  Widget build(BuildContext context) {
    final placeholder = _gradientPlaceholder(fallbackIcon,
        height: double.infinity, text: fallbackText, large: true);
    if (!isUsable(url)) return placeholder;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stack) => placeholder,
    );
  }
}

Widget _gradientPlaceholder(IconData icon,
    {double height = 140, String? text, bool large = false}) {
  final hasText = text != null && text.trim().isNotEmpty;
  return Container(
    height: height,
    width: double.infinity,
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [CharityConnectTheme.primaryColor, CharityConnectTheme.accentColor],
      ),
    ),
    child: Center(
      child: hasText
          ? Text(
              text.trim(),
              style: TextStyle(
                fontSize: large ? 64 : 48,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: Colors.white.withOpacity(0.9),
              ),
            )
          : Icon(icon, size: 40, color: Colors.white.withOpacity(0.7)),
    ),
  );
}

Widget _metaRow(IconData icon, String text) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 14, color: CharityConnectTheme.secondaryTextColor),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 12.5,
            color: CharityConnectTheme.secondaryTextColor,
          ),
        ),
      ),
    ],
  );
}

/// An event/activity card: image header with a status badge, title, org
/// name, and date/time/location metadata rows.
class EventCard extends StatelessWidget {
  final String title;
  final String? orgName;
  final DateTime? dateTime;
  /// Defaults to [dateTime] + 1 hour when not given.
  final DateTime? endDateTime;
  final String? location;
  /// e.g. "Hosted by Fish (Admin)"; hidden when empty.
  final String? hostedBy;
  final String? imageUrl;
  final bool isJoined;
  final VoidCallback? onTap;

  const EventCard({
    super.key,
    required this.title,
    this.orgName,
    this.dateTime,
    this.endDateTime,
    this.location,
    this.hostedBy,
    this.imageUrl,
    this.isJoined = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              _cardImageHeader(imageUrl: imageUrl, fallbackIcon: Icons.event),
              Positioned(
                top: 12,
                left: 12,
                child: CardBadge(
                  label: isJoined ? 'Joined' : 'Event',
                  color: isJoined ? CharityConnectTheme.successColor : CharityConnectTheme.primaryColor,
                  icon: isJoined ? Icons.check_circle : Icons.event,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: CharityConnectTheme.textColor,
                  ),
                ),
                if (orgName != null && orgName!.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    orgName!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: CharityConnectTheme.primaryColor,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                if (dateTime != null)
                  _metaRow(Icons.calendar_today,
                      '${DateFormat('EEE, MMM d').format(dateTime!)} · ${EventTime.timeRange(dateTime!, endDateTime)}'),
                if (hostedBy != null && hostedBy!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _metaRow(Icons.star_outline, hostedBy!),
                ],
                if (location != null && location!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _metaRow(Icons.location_on_outlined, location!),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An organization/branch card: banner image, name, and a short
/// description snippet.
class OrgCard extends StatelessWidget {
  final String name;
  final String? photoUrl;
  final String? description;
  final VoidCallback? onTap;
  final String actionLabel;

  const OrgCard({
    super.key,
    required this.name,
    this.photoUrl,
    this.description,
    this.onTap,
    this.actionLabel = 'View organization',
  });

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              _cardImageHeader(
                  imageUrl: photoUrl,
                  fallbackIcon: Icons.groups,
                  fallbackText: initialsOf(name)),
              Positioned(
                top: 12,
                left: 12,
                child: CardBadge(
                  label: 'Organization',
                  color: CharityConnectTheme.primaryColor,
                  icon: Icons.groups,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: CharityConnectTheme.textColor,
                  ),
                ),
                if (description != null && description!.trim().isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    description!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: CharityConnectTheme.secondaryTextColor,
                      height: 1.35,
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text(
                      actionLabel,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: CharityConnectTheme.primaryColor,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.arrow_forward, size: 14, color: CharityConnectTheme.primaryColor),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An announcement card: small icon avatar + org name + description + when.
class AnnouncementCard extends StatelessWidget {
  final String description;
  final String? orgName;
  final String postedBy;
  final DateTime? timestamp;
  final VoidCallback? onDelete;

  const AnnouncementCard({
    super.key,
    required this.description,
    this.orgName,
    this.postedBy = 'Unknown',
    this.timestamp,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return _CardShell(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: CharityConnectTheme.accentColor.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(Icons.campaign, color: CharityConnectTheme.accentColor, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (orgName != null && orgName!.isNotEmpty)
                    Text(
                      orgName!,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: CharityConnectTheme.primaryColor,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: const TextStyle(fontSize: 14, color: CharityConnectTheme.textColor, height: 1.35),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          [
                            if (timestamp != null) DateFormat.yMMMd().add_jm().format(timestamp!),
                            'by $postedBy',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: CharityConnectTheme.secondaryTextColor),
                        ),
                      ),
                      if (onDelete != null)
                        GestureDetector(
                          onTap: onDelete,
                          child: const Icon(Icons.delete_outline, size: 20, color: CharityConnectTheme.errorColor),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A pill-shaped filter chip matching the reference screens' filter bars.
class PillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? CharityConnectTheme.primaryColor : Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected ? CharityConnectTheme.primaryColor : Colors.grey.shade300,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: selected ? Colors.white : CharityConnectTheme.secondaryTextColor),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : CharityConnectTheme.textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A rounded search bar matching the reference screens.
class AppSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;

  const AppSearchField({
    super.key,
    required this.controller,
    this.hintText = 'Search...',
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(Icons.search, color: CharityConnectTheme.secondaryTextColor),
        suffixIcon: controller.text.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.clear, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged?.call('');
                },
              )
            : null,
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: Colors.grey.shade300),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: CharityConnectTheme.primaryColor),
        ),
      ),
    );
  }
}

/// A simple centered empty-state block used across list screens.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;

  const EmptyState({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      // Fill the available width so the content is always centered, no
      // matter how the parent aligns its children.
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CharityConnectTheme.secondaryTextColor, fontSize: 14),
          ),
        ],
      ),
    );
  }
}

/// Back button for pages whose header is a photo or logo. A white circle with
/// a dark arrow stays visible on any image, including white logos.
class ImageBackButton extends StatelessWidget {
  const ImageBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        shadowColor: Colors.black45,
        child: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back, color: CharityConnectTheme.textColor),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
    );
  }
}

/// Round profile picture. Shows the network photo when there is one,
/// otherwise a person silhouette scaled to fill the circle (head near the
/// top, shoulders running off the bottom edge).
class PersonAvatar extends StatelessWidget {
  final String? imageUrl;
  final double radius;
  final Color backgroundColor;
  final Color iconColor;

  const PersonAvatar({
    super.key,
    this.imageUrl,
    this.radius = 22,
    this.backgroundColor = const Color(0xFFDCE3F2),
    this.iconColor = const Color(0xFF8E9CBE),
  });

  bool get _hasPhoto =>
      imageUrl != null && imageUrl!.isNotEmpty && imageUrl != 'null';

  @override
  Widget build(BuildContext context) {
    if (_hasPhoto) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: backgroundColor,
        backgroundImage: NetworkImage(imageUrl!),
      );
    }
    final d = radius * 2;
    // Icons.person draws its figure between y=4 and y=20 of a 24-unit box.
    // At 1.25× the circle, the head lands ~15% from the top and the
    // shoulders reach the bottom edge, where the circle crops them.
    final iconSize = d * 1.25;
    return ClipOval(
      child: Container(
        width: d,
        height: d,
        color: backgroundColor,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              top: -d * 0.058,
              left: (d - iconSize) / 2,
              child: Icon(Icons.person, size: iconSize, color: iconColor),
            ),
          ],
        ),
      ),
    );
  }
}
