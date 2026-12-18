import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:rmhconnect/theme.dart';

/// The RMHConnect logo: the app icon above the app name.
/// Used on the splash, welcome and login screens. [height] is the total
/// space it takes, so it can replace the old 450-high logo image directly.
class BrandLogo extends StatelessWidget {
  final double height;
  const BrandLogo({super.key, this.height = 450});

  static const String name = 'RMHConnect';

  @override
  Widget build(BuildContext context) {
    final iconSize = height * 0.42;
    return SizedBox(
      height: height,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(iconSize * 0.22),
            child: Image.asset(
              'assets/icon/icon.png',
              width: iconSize,
              height: iconSize,
              fit: BoxFit.cover,
            ),
          ),
          SizedBox(height: height * 0.05),
          Text(
            name,
            textAlign: TextAlign.center,
            style: GoogleFonts.atkinsonHyperlegible(
              fontSize: height * 0.095,
              fontWeight: FontWeight.w700,
              color: CharityConnectTheme.primaryColor,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}
