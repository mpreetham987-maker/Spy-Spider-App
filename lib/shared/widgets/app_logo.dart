import 'package:flutter/material.dart';

/// Displays the exact SPY SPIDER logo supplied by the user.
/// The source image is kept as a Flutter asset so all in-app logo placements
/// use the same original artwork.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.size = 112, this.glow = true});

  final double size;

  /// Kept for existing call sites. The supplied logo is opaque and is
  /// intentionally displayed without generated effects or recoloring.
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: Image.asset(
        'assets/images/spy_spider_app_logo_transparent.png',
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'SPY SPIDER VISION logo',
      ),
    );
  }
}
