import 'package:flutter/material.dart';
import 'package:rmhconnect/widgets/app_cards.dart';

class Discovery extends StatelessWidget {
  final String name;
  final String photo;
  final String? info;
  final VoidCallback? onTap;

  const Discovery({
    super.key,
    required this.name,
    required this.photo,
    this.info,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return OrgCard(
      name: name,
      photoUrl: photo,
      description: info,
      onTap: onTap,
    );
  }
}
