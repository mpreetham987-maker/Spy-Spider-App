import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/constants/app_constants.dart';
import '../../../shared/widgets/app_logo.dart';
import '../../dashboard/screens/dashboard_screen.dart';

/// First screen shown on launch.
///
/// Complete redesign from the old flat-charcoal-background version:
/// the same "Royal Midnight" gradient + gold/amethyst glow used
/// everywhere else in the app, an original faceted spider-crest mark
/// (not the flat asterisk-style glyph the old splash used), a rotating
/// hairline halo, and a staged fade/scale/shimmer sequence — no
/// spinner, no progress bar chatter — before handing off to the
/// dashboard.
///
/// The native launch_background (Android/iOS) is set to the same
/// charcoal base color as [AppColors.charcoal], so this screen's first
/// frame lands on an already-matching background instead of the
/// jarring plain-black flash the app used to show before Flutter's
/// first frame painted.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _haloController;

  @override
  void initState() {
    super.initState();
    _haloController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat();
    Future.delayed(AppConstants.splashDuration, _goToDashboard);
  }

  @override
  void dispose() {
    _haloController.dispose();
    super.dispose();
  }

  void _goToDashboard() {
    if (!mounted) return;
    // Defensive: navigation itself can't meaningfully throw here, but
    // guarding it means a mistimed hot-reload/route-table edit can
    // never turn "go to dashboard" into an uncaught crash on launch.
    try {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: AppConstants.animMedium,
          pageBuilder: (_, animation, __) => FadeTransition(
            opacity: animation,
            child: const DashboardScreen(),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const DashboardScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.charcoal,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final logoSize = math.min(112.0, math.min(width * 0.32, height * 0.17));
            final haloSize = math.min(196.0, math.min(width * 0.54, height * 0.30));
            final titleSize = math.max(16.0, math.min(26.0, width * 0.072));
            final taglineSize = math.max(8.0, math.min(11.5, width * 0.032));
            // Start the wordmark after the halo's bottom edge, with clear space.
            final titleTop = height / 2 + haloSize / 2 + AppConstants.spaceLg;

            return Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFF0B0A16),
                        Color(0xFF15122A),
                        Color(0xFF0B0A16),
                      ],
                    ),
                  ),
                ),

                Center(
                  child: Container(
                    width: math.min(280.0, width * 0.78),
                    height: math.min(280.0, width * 0.78),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          AppColors.cyan.withValues(alpha: 0.14),
                          AppColors.amethyst.withValues(alpha: 0.06),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                )
                    .animate()
                    .fadeIn(duration: 1400.ms, curve: Curves.easeOut)
                    .scale(
                      begin: const Offset(0.7, 0.7),
                      end: const Offset(1, 1),
                      duration: 1900.ms,
                      curve: Curves.easeOutCubic,
                    ),

                Center(
                  child: AnimatedBuilder(
                    animation: _haloController,
                    builder: (context, child) => Transform.rotate(
                      angle: _haloController.value * 2 * math.pi,
                      child: child,
                    ),
                    child: SizedBox.square(
                      dimension: haloSize,
                      child: CustomPaint(painter: _HaloPainter()),
                    ),
                  ),
                ).animate().fadeIn(delay: 300.ms, duration: 1200.ms),

                // Keep the eye at the exact center of the screen and halo.
                Center(
                  child: AppLogo(size: logoSize)
                      .animate()
                      .fadeIn(duration: 900.ms, curve: Curves.easeOut)
                      .scale(
                        begin: const Offset(0.78, 0.78),
                        end: const Offset(1, 1),
                        duration: 900.ms,
                        curve: Curves.easeOutCubic,
                      ),
                ),

                Positioned(
                  top: titleTop,
                  left: 16,
                  right: 16,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 34,
                        height: 1.4,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Colors.transparent,
                              AppColors.cyan.withValues(alpha: 0.85),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      )
                          .animate(delay: 250.ms)
                          .fadeIn(duration: 600.ms)
                          .scaleX(
                            begin: 0,
                            end: 1,
                            duration: 600.ms,
                            curve: Curves.easeOutCubic,
                          ),
                      const SizedBox(height: AppConstants.spaceMd),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppConstants.appName,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.outfit(
                            fontSize: titleSize,
                            fontWeight: FontWeight.w700,
                            letterSpacing: math.min(4.0, width * 0.011),
                            color: AppColors.textPrimary,
                          ),
                        )
                            .animate(delay: 350.ms)
                            .fadeIn(duration: 700.ms)
                            .slideY(
                              begin: 0.25,
                              end: 0,
                              duration: 700.ms,
                              curve: Curves.easeOutCubic,
                            )
                            .shimmer(
                              delay: 1100.ms,
                              duration: 1400.ms,
                              color: AppColors.cyan.withValues(alpha: 0.55),
                            ),
                      ),
                      const SizedBox(height: AppConstants.spaceSm),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          AppConstants.appTagline,
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: taglineSize,
                            letterSpacing: math.min(2.4, width * 0.006),
                            fontWeight: FontWeight.w500,
                            color: AppColors.textTertiary,
                          ),
                        ).animate(delay: 600.ms).fadeIn(duration: 700.ms),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A slow-rotating hairline ring with two brighter gold arcs — ambient
/// motion behind the crest, evoking a rotating halo/orbit rather than
/// a loading spinner (it never implies progress, it's purely
/// atmospheric).
class _HaloPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final basePaint = Paint()
      ..color = AppColors.cyan.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, radius, basePaint);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          AppColors.cyan.withValues(alpha: 0.9),
          Colors.transparent,
        ],
        stops: const [0.0, 0.5, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      0,
      math.pi * 0.55,
      false,
      arcPaint,
    );
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      math.pi,
      math.pi * 0.35,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
