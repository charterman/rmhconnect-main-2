import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

/// Profile picture used on the profile headers. [pfp] is kept for existing
/// callers; the default silhouette now comes from [PersonAvatar].
class Profilephoto extends StatelessWidget {
  final String pfp;
  final String? imageUrl;
  final double radius;
  const Profilephoto({super.key, required this.pfp, this.imageUrl, this.radius = 50});

  @override
  Widget build(BuildContext context) {
    return PersonAvatar(imageUrl: imageUrl, radius: radius);
  }
}
