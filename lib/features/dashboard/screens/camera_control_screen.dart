import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../providers/camera_provider.dart';
import '../../../providers/robot_provider.dart';
import '../../../shared/widgets/emergency_stop_button.dart';
import '../../../shared/widgets/status_badge.dart';
import '../../camera/widgets/mjpeg_stream_view.dart';
import '../../manual_control/widgets/leg_control_card.dart';

/// Combined camera + control screen: the ESP32-CAM live feed fills the
/// top (large, unobstructed — no overlay text on top of it), a
/// full-width emergency stop sits directly below the feed, and the
/// controller surface (circular joystick, pose macros, servo fine-control)
/// fills the rest. AI detection lives on its own screen, not here.
///
/// No phone camera, no fake HUD elements. Every control is disabled
/// whenever the robot isn't connected or is emergency-stopped.
class CameraControlScreen extends StatefulWidget {
  const CameraControlScreen({super.key});

  @override
  State<CameraControlScreen> createState() => _CameraControlScreenState();
}

class _CameraControlScreenState extends State<CameraControlScreen> {
  bool _servosExpanded = false;

  static const _legIcons = {
    'Front Left': Icons.north_west_rounded,
    'Front Right': Icons.north_east_rounded,
    'Rear Left': Icons.south_west_rounded,
    'Rear Right': Icons.south_east_rounded,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<CameraProvider>().connect();
    });
  }

  @override
  Widget build(BuildContext context) {
    final robot = context.watch<RobotProvider>();
    final camera = context.watch<CameraProvider>();
    final connected = robot.isConnected;
    final stopped = robot.emergencyStopped;
    final controlsEnabled = robot.canControl;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: context.palette.backgroundGradient,
          ),
        ),
        child: SafeArea(
        child: Column(
          children: [
            // ---------------- Camera feed (top, large, clean) ----------------
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppConstants.spaceLg,
                AppConstants.spaceMd,
                AppConstants.spaceLg,
                AppConstants.spaceSm,
              ),
              child: AspectRatio(
                aspectRatio: 16 / 12, // larger feed, unobstructed view
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppConstants.radiusXLarge),
                  child: MjpegStreamView(
                    streamUrl: camera.streamUrl,
                    onFrame: (_) => camera.reportFrameReceived(),
                  ),
                ),
              ),
            ).animate().fadeIn(duration: AppConstants.animMedium),

            // ---------------- Emergency stop: full-width, directly under feed ----------------
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppConstants.spaceLg,
                0,
                AppConstants.spaceLg,
                AppConstants.spaceSm,
              ),
              child: EmergencyStopButton(
                enabled: connected,
                onPressed: () => robot.emergencyStop(),
              ),
            ),

            if (!connected) const _NotConnectedBanner(),
            if (stopped) _EmergencyBanner(onClear: () => robot.clearEmergencyStop()),

            // ---------------- Controller (bottom) ----------------
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.spaceLg,
                  AppConstants.spaceSm,
                  AppConstants.spaceLg,
                  AppConstants.spaceXxl,
                ),
                children: [
                  Row(
                    children: [
                      Text(
                        'CONTROLLER',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          color: context.palette.textTertiary,
                        ),
                      ),
                      const Spacer(),
                      StatusBadge(
                        label: stopped
                            ? 'E-STOP ACTIVE'
                            : (connected ? 'LINK ACTIVE' : 'NO LINK'),
                        level: stopped
                            ? StatusLevel.warning
                            : (connected ? StatusLevel.connected : StatusLevel.idle),
                        dense: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppConstants.spaceMd),

                  // Circular drive joystick + pose controls.
                  // diamond side by side, mirroring the approved mockup.
                  _ControllerPad(enabled: controlsEnabled, robot: robot),

                  const SizedBox(height: AppConstants.spaceXl),

                  // Servo fine-control, collapsed by default.
                  InkWell(
                    borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
                    onTap: () => setState(() => _servosExpanded = !_servosExpanded),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          Text(
                            'SERVO FINE CONTROL · 8 CHANNELS',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.2,
                              color: context.palette.textTertiary,
                            ),
                          ),
                          const Spacer(),
                          Icon(
                            _servosExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 18,
                            color: context.palette.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (_servosExpanded) ...[
                    const SizedBox(height: AppConstants.spaceMd),
                    for (final legEntry in AppConstants.legServoMap.entries) ...[
                      LegControlCard(
                        legName: legEntry.key,
                        legIcon: _legIcons[legEntry.key] ?? Icons.circle,
                        enabled: controlsEnabled,
                        servos: legEntry.value
                            .map((channel) => robot.servo(channel))
                            .toList(),
                        onServoChanged: (channel, angle) =>
                            robot.setServoAngle(channel, angle),
                        onServoChangeEnd: (channel, angle) =>
                            robot.setServoAngle(channel, angle),
                      ),
                      const SizedBox(height: AppConstants.spaceMd),
                    ],
                  ],
                ],
              ).animate().fadeIn(duration: AppConstants.animMedium),
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _NotConnectedBanner extends StatelessWidget {
  const _NotConnectedBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        AppConstants.spaceLg,
        0,
        AppConstants.spaceLg,
        AppConstants.spaceMd,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spaceMd,
        vertical: AppConstants.spaceSm + 2,
      ),
      decoration: BoxDecoration(
        color: context.palette.statusWarning.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppConstants.radiusSmall),
        border: Border.all(color: context.palette.statusWarning.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.bluetooth_disabled_rounded,
              size: 16, color: context.palette.statusWarning),
          const SizedBox(width: AppConstants.spaceSm),
          Expanded(
            child: Text(
              'Connect the robot to enable controls.',
              style: GoogleFonts.inter(fontSize: 12, color: context.palette.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmergencyBanner extends StatelessWidget {
  const _EmergencyBanner({required this.onClear});
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        AppConstants.spaceLg,
        0,
        AppConstants.spaceLg,
        AppConstants.spaceMd,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppConstants.spaceMd,
        vertical: AppConstants.spaceSm + 2,
      ),
      decoration: BoxDecoration(
        color: context.palette.statusEmergency.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(AppConstants.radiusSmall),
        border: Border.all(color: context.palette.statusEmergency.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.report_rounded, size: 16, color: context.palette.statusEmergency),
          const SizedBox(width: AppConstants.spaceSm),
          Expanded(
            child: Text(
              'Emergency stop is active. All controls are locked.',
              style: GoogleFonts.inter(fontSize: 12, color: context.palette.textSecondary),
            ),
          ),
          TextButton(
            onPressed: onClear,
            child: Text(
              'CLEAR',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: context.palette.statusEmergency,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Circular joystick for the existing Forward/Backward/Left/Right/Stop
/// gait commands. Returning the thumb to center or releasing it sends Stop.
class _ControllerPad extends StatelessWidget {
  const _ControllerPad({required this.enabled, required this.robot});

  final bool enabled;
  final RobotProvider robot;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusXLarge),
          gradient: RadialGradient(
            center: const Alignment(0, -0.2),
            radius: 1.1,
            colors: [
              palette.surfaceHigh,
              palette.surface,
            ],
          ),
          border: Border.all(color: palette.glassStroke),
          boxShadow: [
            BoxShadow(
              color: palette.shadow,
              blurRadius: 30,
              offset: const Offset(0, 14),
            ),
            BoxShadow(
              color: Colors.white.withValues(alpha: 0.03),
              blurRadius: 1,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        // The two housings are sized FROM the width Flutter actually gives
        // us, not from a guessed constant — so on any phone, big or small,
        // "two circles + the gap between them" can never exceed what's
        // available. This is what the previous fixed 212dp version got
        // wrong: it assumed a screen width instead of measuring it, which
        // is what produced the "RIGHT OVERFLOWED BY 113 PIXELS" crash.
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final housingSize =
                ((constraints.maxWidth - gap) / 2).clamp(0.0, 215.0).toDouble();

            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _housing(
                  label: 'DRAG · RELEASE TO STOP',
                  size: housingSize,
                  child: _CircularJoystick(
                    size: housingSize,
                    enabled: enabled,
                    robot: robot,
                  ),
                ),
                SizedBox(width: gap),
                _housing(
                  label: 'POSE',
                  size: housingSize,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Positioned(
                        top: 0,
                        child: _ActionButton(
                          enabled: enabled,
                          size: housingSize * 0.32,
                          label: 'Stand',
                          icon: Icons.height_rounded,
                          onTap: () => robot.standPose(),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        child: _ActionButton(
                          enabled: enabled,
                          size: housingSize * 0.32,
                          label: 'Sit',
                          icon: Icons.expand_more_rounded,
                          onTap: () => robot.sitPose(),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        child: _ActionButton(
                          enabled: enabled,
                          size: housingSize * 0.32,
                          // A walking-human pictogram didn't fit a
                          // 4-legged robot — a paw print reads correctly
                          // at a glance.
                          label: 'Walk',
                          icon: Icons.pets_rounded,
                          onTap: () => robot.walkGait(),
                        ),
                      ),
                      Positioned(
                        right: 0,
                        child: _ActionButton(
                          enabled: enabled,
                          size: housingSize * 0.32,
                          label: 'Reset',
                          icon: Icons.restart_alt_rounded,
                          onTap: () => robot.resetPose(),
                        ),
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

  /// Shared recessed circular housing behind both the joystick and the
  /// pose diamond, so the two controls read as one cohesive controller
  /// rather than two unrelated widgets bolted together.
  ///
  /// Rendered as liquid glass — a blurred, translucent disc with a
  /// curved top specular highlight — with no hairline ring around the
  /// outside, so the housing reads as one continuous glass surface
  /// instead of two circles with a drawn outline on top.
  Widget _housing({required String label, required double size, required Widget child}) {
    return Builder(
      builder: (context) {
        final palette = context.palette;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: size,
              height: size,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  RepaintBoundary(
                    child: ClipOval(
                    child: BackdropFilter(
                      // 12, not 22 — same reasoning as GlassCard: blur
                      // cost scales with sigma², and these two housings
                      // repaint every frame while a theme-switch or any
                      // other palette animation is running.
                      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                      child: Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.3, -0.4),
                            radius: 1.1,
                            colors: [
                              palette.surfaceHigh.withValues(alpha: 0.55),
                              palette.surface.withValues(alpha: 0.42),
                            ],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: palette.shadow,
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: CustomPaint(
                          size: Size(size, size),
                          painter: _LiquidGlassSheenPainter(),
                        ),
                      ),
                    ),
                    ),
                  ),
                  child,
                ],
              ),
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.4,
                color: palette.textTertiary,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Paints the curved specular highlight arc across the top of a
/// liquid-glass disc — the detail that makes a blurred translucent
/// circle read as glass catching light rather than a flat tinted disc.
/// No outline is drawn; the housing's edge is defined only by the
/// [ClipOval] + blur, not a stroked ring.
class _LiquidGlassSheenPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final highlight = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.55),
        radius: 0.9,
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, highlight);

    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.045
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          Colors.white.withValues(alpha: 0.0),
          Colors.white.withValues(alpha: 0.35),
          Colors.white.withValues(alpha: 0.0),
        ],
      ).createShader(rect);

    final arcRect = rect.deflate(size.width * 0.035);
    canvas.drawArc(arcRect, 3.6, 1.6, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Circular analog joystick with a bounded thumb drag and eight-direction
/// gait command selection. The housing scales to the available screen width.
class _CircularJoystick extends StatefulWidget {
  const _CircularJoystick({
    required this.size,
    required this.enabled,
    required this.robot,
  });

  final double size;
  final bool enabled;
  final RobotProvider robot;

  @override
  State<_CircularJoystick> createState() => _CircularJoystickState();
}

class _CircularJoystickState extends State<_CircularJoystick> {
  Offset _stickOffset = Offset.zero;
  String _activeCommand = 'X';

  void _updateStick(Offset localPosition) {
    if (!widget.enabled) return;
    final center = Offset(widget.size / 2, widget.size / 2);
    final maxDistance = widget.size * 0.28;
    var offset = localPosition - center;
    final distance = offset.distance;
    if (distance > maxDistance) {
      offset = offset * (maxDistance / distance);
    }
    setState(() => _stickOffset = offset);

    final dx = offset.dx.abs();
    final dy = offset.dy.abs();
    String command;
    if (offset.distance < maxDistance * 0.22) {
      command = 'X';
    } else {
      // Divide the circle into eight 45-degree sectors. A diagonal
      // sector begins 22.5 degrees from either cardinal direction.
      const diagonalAxisRatio = 0.41421356237;
      final diagonal = dx > dy
          ? dy >= dx * diagonalAxisRatio
          : dx >= dy * diagonalAxisRatio;
      if (diagonal) {
        final vertical = offset.dy < 0 ? 'F' : 'B';
        final horizontal = offset.dx < 0 ? 'L' : 'R';
        command = '$vertical$horizontal';
      } else {
        command = dx > dy
            ? (offset.dx < 0 ? 'L' : 'R')
            : (offset.dy < 0 ? 'F' : 'B');
      }
    }
    if (command == _activeCommand) return;

    final wasMoving = _activeCommand != 'X';
    _activeCommand = command;
    if (command == 'X') {
      if (wasMoving) widget.robot.stopMovement();
      return;
    }

    HapticFeedback.selectionClick();
    if (command == 'F') {
      widget.robot.moveForward();
    } else if (command == 'B') {
      widget.robot.moveBackward();
    } else if (command == 'L') {
      widget.robot.turnLeft();
    } else if (command == 'R') {
      widget.robot.turnRight();
    } else if (command == 'FL') {
      widget.robot.moveForwardLeft();
    } else if (command == 'FR') {
      widget.robot.moveForwardRight();
    } else if (command == 'BL') {
      widget.robot.moveBackwardLeft();
    } else if (command == 'BR') {
      widget.robot.moveBackwardRight();
    }
  }

  void _releaseStick() {
    final wasMoving = _activeCommand != 'X';
    _activeCommand = 'X';
    setState(() => _stickOffset = Offset.zero);
    if (wasMoving) widget.robot.stopMovement();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = widget.size;
    final knobSize = size * 0.33;
    final iconSize = size * 0.13;
    final center = size / 2;

    return Opacity(
      opacity: widget.enabled ? 1.0 : 0.55,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: widget.enabled
            ? (details) => _updateStick(details.localPosition)
            : null,
        onPanUpdate: widget.enabled
            ? (details) => _updateStick(details.localPosition)
            : null,
        onPanEnd: widget.enabled ? (_) => _releaseStick() : null,
        onPanCancel: widget.enabled ? _releaseStick : null,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [palette.surfaceHigh, palette.surface],
                    ),
                    border: Border.all(color: palette.glassStroke),
                    boxShadow: [
                      BoxShadow(
                        color: palette.shadow.withValues(alpha: 0.55),
                        blurRadius: 16,
                        offset: const Offset(0, 7),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: CustomPaint(
                  painter: _JoystickGuidePainter(palette.glassStroke),
                ),
              ),
              Positioned(
                left: center - iconSize / 2,
                top: size * 0.055,
                child: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  size: iconSize,
                  color: palette.textTertiary,
                ),
              ),
              Positioned(
                right: size * 0.055,
                top: center - iconSize / 2,
                child: Icon(
                  Icons.keyboard_arrow_right_rounded,
                  size: iconSize,
                  color: palette.textTertiary,
                ),
              ),
              Positioned(
                left: center - iconSize / 2,
                bottom: size * 0.055,
                child: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: iconSize,
                  color: palette.textTertiary,
                ),
              ),
              Positioned(
                left: size * 0.055,
                top: center - iconSize / 2,
                child: Icon(
                  Icons.keyboard_arrow_left_rounded,
                  size: iconSize,
                  color: palette.textTertiary,
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 70),
                curve: Curves.easeOut,
                left: center + _stickOffset.dx - knobSize / 2,
                top: center + _stickOffset.dy - knobSize / 2,
                child: Container(
                  width: knobSize,
                  height: knobSize,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [palette.gold, palette.gold.withValues(alpha: 0.72)],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.62),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: palette.gold.withValues(alpha: 0.36),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                      BoxShadow(
                        color: palette.shadow,
                        blurRadius: 8,
                        offset: const Offset(3, 4),
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.gamepad_rounded,
                    size: knobSize * 0.42,
                    color: palette.surface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _JoystickGuidePainter extends CustomPainter {
  const _JoystickGuidePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width * 0.28;
    final guide = Paint()
      ..color = color.withValues(alpha: 0.46)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final axis = Paint()
      ..color = color.withValues(alpha: 0.24)
      ..strokeWidth = 1;

    canvas.drawCircle(center, radius, guide);
    canvas.drawLine(
      center - Offset(radius, 0),
      center + Offset(radius, 0),
      axis,
    );
    canvas.drawLine(
      center - Offset(0, radius),
      center + Offset(0, radius),
      axis,
    );
  }

  @override
  bool shouldRepaint(covariant _JoystickGuidePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// One vertex of the Stand/Sit/Walk/Reset pose diamond, visually paired
/// with [_CircularJoystick] so both controls share the same style.
/// Sized relative to the housing computed by [_ControllerPad].
class _ActionButton extends StatefulWidget {
  const _ActionButton({
    required this.enabled,
    required this.size,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final bool enabled;
  final double size;
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final size = widget.size;

    return GestureDetector(
      onTapDown: (_) {
        _setPressed(true);
        if (widget.enabled) HapticFeedback.selectionClick();
      },
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: widget.enabled ? widget.onTap : null,
          splashColor: palette.gold.withValues(alpha: 0.16),
          child: AnimatedScale(
            scale: _pressed ? 0.90 : 1.0,
            duration: const Duration(milliseconds: 110),
            curve: Curves.easeOut,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              curve: Curves.easeOut,
              width: size,
              height: size,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [palette.surfaceHigh, palette.surface],
                ),
                border: Border.all(color: palette.glassStroke),
                boxShadow: [
                  BoxShadow(
                    color: palette.gold.withValues(alpha: _pressed ? 0.35 : 0.0),
                    blurRadius: _pressed ? 16 : 0,
                    spreadRadius: _pressed ? 1 : 0,
                  ),
                  BoxShadow(
                    color: palette.shadow,
                    blurRadius: 8,
                    offset: const Offset(3, 3),
                  ),
                  BoxShadow(
                    color: Colors.white.withValues(alpha: 0.06),
                    blurRadius: 6,
                    offset: const Offset(-2, -2),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(widget.icon, color: palette.gold, size: size * 0.28),
                  SizedBox(height: size * 0.03),
                  Text(
                    widget.label,
                    style: GoogleFonts.inter(
                      fontSize: (size * 0.14).clamp(8.0, 10.5),
                      fontWeight: FontWeight.w600,
                      color: palette.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
