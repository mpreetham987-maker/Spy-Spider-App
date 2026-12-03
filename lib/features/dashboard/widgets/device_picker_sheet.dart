import 'package:flutter/material.dart';
import '../../../data/services/bluetooth_service.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_constants.dart';
import '../../../providers/robot_provider.dart';
import '../../../shared/widgets/glass_card.dart';

/// Modal bottom sheet: scan for nearby/bonded Bluetooth devices and
/// connect to the one running the robot's firmware.
class DevicePickerSheet extends StatefulWidget {
  const DevicePickerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const DevicePickerSheet(),
    );
  }

  @override
  State<DevicePickerSheet> createState() => _DevicePickerSheetState();
}

class _DevicePickerSheetState extends State<DevicePickerSheet> {
  bool _connectingTo;
  String? _connectingAddress;

  _DevicePickerSheetState() : _connectingTo = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<RobotProvider>().scanForDevices();
    });
  }

  Future<void> _connect(RobotBleDevice device) async {
    setState(() {
      _connectingTo = true;
      _connectingAddress = device.address;
    });
    final ok = await context.read<RobotProvider>().connectToDevice(device);
    if (!mounted) return;
    setState(() => _connectingTo = false);
    if (ok) {
      Navigator.of(context).pop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not connect. Try again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final robot = context.watch<RobotProvider>();

    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.46,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.charcoalElevated,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppConstants.radiusXLarge),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppConstants.spaceLg,
            AppConstants.spaceSm,
            AppConstants.spaceLg,
            AppConstants.spaceLg,
          ),
          child: Column(
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.textTertiary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                children: [
                  Text(
                    'NEARBY DEVICES',
                    style: GoogleFonts.outfit(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  if (robot.isScanning)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppColors.cyan,
                      ),
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: AppColors.cyan),
                      onPressed: () => context.read<RobotProvider>().scanForDevices(),
                    ),
                ],
              ),
              const SizedBox(height: AppConstants.spaceSm),
              Text(
                'Showing nearby BLE devices. SPY-SPIDER is marked when found; Classic Bluetooth devices are not scanned.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppConstants.spaceMd),
              if (!robot.isScanning &&
                  robot.discoveredDevices.isNotEmpty &&
                  !robot.discoveredDevices.any((device) => device.isSpiderRobot))
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppConstants.spaceSm),
                  padding: const EdgeInsets.all(AppConstants.spaceMd),
                  decoration: BoxDecoration(
                    color: AppColors.cyan.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
                    border: Border.all(
                      color: AppColors.cyan.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: AppColors.cyan,
                      ),
                      const SizedBox(width: AppConstants.spaceSm),
                      Expanded(
                        child: Text(
                          'Robot not found yet. Other nearby BLE devices are still shown.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: robot.permissionDenied
                    ? _PermissionDeniedState(
                        onOpenSettings: () => robot.openPermissionSettings(),
                        onRetry: () => robot.scanForDevices(),
                      )
                    : robot.discoveredDevices.isEmpty
                        ? _EmptyState(
                            scanning: robot.isScanning,
                            scanFailed: robot.btState == BtConnectionState.error,
                          )
                        : ListView.separated(
                            controller: scrollController,
                            itemCount: robot.discoveredDevices.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: AppConstants.spaceSm),
                            itemBuilder: (context, index) {
                              final device = robot.discoveredDevices[index];
                              final isThisConnecting = _connectingTo &&
                                  _connectingAddress == device.address;
                              final canConnect = device.isSpiderRobot &&
                                  device.isConnectable &&
                                  !_connectingTo;
                              return GlassCard(
                                onTap: canConnect ? () => _connect(device) : null,
                                padding: const EdgeInsets.all(AppConstants.spaceMd),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      height: 38,
                                      decoration: BoxDecoration(
                                        color: (device.isSpiderRobot
                                                ? AppColors.cyan
                                                : AppColors.textTertiary)
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(11),
                                      ),
                                      child: Icon(
                                        device.isSpiderRobot
                                            ? Icons.smart_toy_rounded
                                            : Icons.bluetooth_rounded,
                                        color: device.isSpiderRobot
                                            ? AppColors.cyan
                                            : AppColors.textTertiary,
                                        size: 19,
                                      ),
                                    ),
                                    const SizedBox(width: AppConstants.spaceMd),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            device.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.outfit(
                                              fontWeight: FontWeight.w600,
                                              color: AppColors.textPrimary,
                                              fontSize: 14.5,
                                            ),
                                          ),
                                          Text(
                                            '${device.address}  ·  ${device.rssi} dBm',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.inter(
                                              fontSize: 10.5,
                                              color: AppColors.textTertiary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: AppConstants.spaceSm),
                                    if (isThisConnecting)
                                      const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppColors.cyan,
                                        ),
                                      )
                                    else
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: device.isSpiderRobot
                                              ? AppColors.cyan.withValues(alpha: 0.14)
                                              : AppColors.glassStroke.withValues(alpha: 0.55),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          device.isSpiderRobot
                                              ? (device.isConnectable ? 'ROBOT' : 'OFFLINE')
                                              : 'BLE',
                                          style: GoogleFonts.inter(
                                            fontSize: 9,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 0.5,
                                            color: device.isSpiderRobot
                                                ? AppColors.cyan
                                                : AppColors.textTertiary,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PermissionDeniedState extends StatelessWidget {
  const _PermissionDeniedState({
    required this.onOpenSettings,
    required this.onRetry,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppConstants.spaceLg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.bluetooth_disabled_rounded,
              size: 40,
              color: AppColors.statusWarning.withValues(alpha: 0.7),
            ),
            const SizedBox(height: AppConstants.spaceMd),
            Text(
              'Bluetooth permission needed',
              textAlign: TextAlign.center,
              style: GoogleFonts.outfit(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: AppConstants.spaceSm),
            Text(
              "Grant Bluetooth access so the app can find and pair with your robot.",
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const SizedBox(height: AppConstants.spaceLg),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton(
                  onPressed: onRetry,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    side: const BorderSide(color: AppColors.glassStroke),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spaceMd,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
                    ),
                  ),
                  child: const Text('Try Again'),
                ),
                const SizedBox(width: AppConstants.spaceSm),
                FilledButton(
                  onPressed: onOpenSettings,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.cyan,
                    foregroundColor: AppColors.charcoal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppConstants.spaceMd,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppConstants.radiusMedium),
                    ),
                  ),
                  child: const Text('Open Settings'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.scanning, required this.scanFailed});
  final bool scanning;
  final bool scanFailed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.bluetooth_searching_rounded,
            size: 40,
            color: AppColors.textTertiary.withValues(alpha: 0.6),
          ),
          const SizedBox(height: AppConstants.spaceMd),
          Text(
            scanning
                ? 'Scanning nearby BLE devices…'
                : scanFailed
                    ? 'Bluetooth scan failed. Check that Bluetooth is on and the app has Bluetooth permission.'
                    : 'No nearby BLE devices found. Turn on Bluetooth or move closer, then scan again.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}
