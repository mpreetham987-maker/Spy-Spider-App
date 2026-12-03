import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

/// Nordic-UART-compatible BLE service used by the ESP32 firmware.
const String spiderServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';
const String spiderRxUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const String spiderTxUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

enum BtConnectionState { disconnected, scanning, connecting, connected, error, permissionDenied }

class RobotBleDevice {
  RobotBleDevice(
    this.device,
    this.name, {
    this.rssi = -127,
    this.isConnectable = true,
    this.isSpiderRobot = false,
  });

  final BluetoothDevice device;
  final String name;
  final int rssi;
  final bool isConnectable;
  final bool isSpiderRobot;
  String get address => device.remoteId.str;
}

class RobotBluetoothService {
  RobotBluetoothService();

  final DeviceInfoPlugin _deviceInfo = DeviceInfoPlugin();
  final _stateController = StreamController<BtConnectionState>.broadcast();
  final _statusController = StreamController<String>.broadcast();
  final _devicesController = StreamController<List<RobotBleDevice>>.broadcast();
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connectionSub;
  BluetoothDevice? _device;
  BluetoothCharacteristic? _rx;
  BluetoothCharacteristic? _tx;
  final Map<String, RobotBleDevice> _found = {};
  String _rxBuffer = '';
  BtConnectionState _state = BtConnectionState.disconnected;

  Stream<BtConnectionState> get stateStream => _stateController.stream;
  Stream<String> get statusLines => _statusController.stream;
  Stream<List<RobotBleDevice>> get discoveredDevices => _devicesController.stream;
  BtConnectionState get state => _state;
  bool get isConnected => _state == BtConnectionState.connected;
  RobotBleDevice? get connectedDevice => _device == null ? null : RobotBleDevice(_device!, _device!.platformName.isNotEmpty ? _device!.platformName : 'SPY-SPIDER');

  void _setState(BtConnectionState value) { _state = value; _stateController.add(value); }

  Future<bool> ensureAdapterEnabled() async {
    try {
      if (await FlutterBluePlus.isSupported == false) {
        _setState(BtConnectionState.error);
        return false;
      }

      if (Platform.isAndroid && !await _requestAndroidBlePermissions()) {
        return false;
      }

      var adapterState = FlutterBluePlus.adapterStateNow;
      if (adapterState == BluetoothAdapterState.unknown) {
        adapterState = await FlutterBluePlus.adapterState
            .firstWhere((state) => state != BluetoothAdapterState.unknown)
            .timeout(const Duration(seconds: 12));
      }

      if (Platform.isAndroid && adapterState != BluetoothAdapterState.on) {
        final adapterReady = FlutterBluePlus.adapterState
            .firstWhere((state) => state == BluetoothAdapterState.on)
            .timeout(const Duration(seconds: 12));
        await FlutterBluePlus.turnOn();
        adapterState = await adapterReady;
      }

      if (adapterState == BluetoothAdapterState.on) return true;

      _setState(adapterState == BluetoothAdapterState.unauthorized
          ? BtConnectionState.permissionDenied
          : BtConnectionState.error);
      return false;
    } catch (_) {
      _setState(BtConnectionState.error);
      return false;
    }
  }

  Future<bool> _requestAndroidBlePermissions() async {
    final androidInfo = await _deviceInfo.androidInfo;
    final requiredPermissions = androidInfo.version.sdkInt >= 31
        ? <Permission>[Permission.bluetoothScan, Permission.bluetoothConnect]
        : <Permission>[Permission.locationWhenInUse];
    final statuses = await requiredPermissions.request();
    final granted = requiredPermissions.every(
      (permission) => statuses[permission]?.isGranted == true,
    );
    if (!granted) _setState(BtConnectionState.permissionDenied);
    return granted;
  }

  Future<void> openPermissionSettings() async {
    await openAppSettings();
  }

  Future<void> scanDevices({Duration timeout = const Duration(seconds: 12)}) async {
    if (!await ensureAdapterEnabled()) return;
    _setState(BtConnectionState.scanning);
    _found.clear();
    _devicesController.add(const []);
    try {
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          final d = result.device;
          final name = d.platformName.isNotEmpty
              ? d.platformName
              : result.advertisementData.advName;
          final advertisesSpiderService = result.advertisementData.serviceUuids
              .any((uuid) => uuid.str128.toLowerCase() == spiderServiceUuid);
          final upperName = name.toUpperCase();
          final hasSpiderName =
              upperName.contains('SPY') || upperName.contains('SPIDER');

          // Keep every BLE advertisement visible, even without a name.
          // The service/name flags only identify which result is the robot.
          _found[d.remoteId.str] = RobotBleDevice(
            d,
            name.isNotEmpty ? name : 'Unnamed BLE device',
            rssi: result.rssi,
            isConnectable: result.advertisementData.connectable,
            isSpiderRobot: advertisesSpiderService || hasSpiderName,
          );
        }
        final devices = _found.values.toList()
          ..sort((a, b) {
            if (a.isSpiderRobot != b.isSpiderRobot) {
              return a.isSpiderRobot ? -1 : 1;
            }
            return b.rssi.compareTo(a.rssi);
          });
        _devicesController.add(devices);
      }, onError: (Object _) {
        _setState(BtConnectionState.error);
      });
      // Use this scan's results rather than cached results from an older
      // scan. Keep the listener alive for the complete scan window because
      // startScan() returns when scanning starts, not when it finishes.
      await FlutterBluePlus.startScan(timeout: timeout);
      await Future.delayed(timeout);
    } catch (_) {
      _setState(BtConnectionState.error);
    } finally {
      try {
        if (FlutterBluePlus.isScanningNow) {
          await FlutterBluePlus.stopScan();
        }
      } catch (_) {
        // The scan may already have stopped because its timeout elapsed.
      }
      await _scanSub?.cancel();
      _scanSub = null;
      if (_state == BtConnectionState.scanning) {
        _setState(BtConnectionState.disconnected);
      }
    }
  }

  Future<bool> connect(RobotBleDevice selected) async {
    if (!await ensureAdapterEnabled()) return false;
    _setState(BtConnectionState.connecting);
    try {
      _device = selected.device;
      await _device!.connect(
        timeout: const Duration(seconds: 15),
        autoConnect: false,
        mtu: 185,
        license: License.nonprofit,
      );
      try {
        await _device!.requestConnectionPriority(
          connectionPriorityRequest: ConnectionPriority.high,
        );
      } catch (_) {
        // Low-latency priority is Android-only; other platforms negotiate
        // connection parameters through their native BLE stack.
      }
      _connectionSub = _device!.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _rx = null; _tx = null; _setState(BtConnectionState.disconnected);
        }
      });
      final services = await _device!.discoverServices();
      BluetoothService? service;
      for (final candidate in services) { if (candidate.uuid == Guid(spiderServiceUuid)) { service = candidate; break; } }
      if (service == null) throw Exception('Spy Spider BLE service not found');
      for (final characteristic in service.characteristics) {
        if (characteristic.uuid == Guid(spiderRxUuid)) _rx = characteristic;
        if (characteristic.uuid == Guid(spiderTxUuid)) _tx = characteristic;
      }
      if (_rx == null || _tx == null) throw Exception('BLE UART characteristics missing');
      await _tx!.setNotifyValue(true);
      _notifySub = _tx!.onValueReceived.listen(_handleIncomingBytes);
      _setState(BtConnectionState.connected);
      return true;
    } catch (_) {
      await _device?.disconnect().catchError((_) {});
      _device = null; _rx = null; _tx = null;
      _setState(BtConnectionState.error);
      return false;
    }
  }

  void _handleIncomingBytes(List<int> bytes) {
    _rxBuffer += utf8.decode(bytes, allowMalformed: true);
    while (_rxBuffer.contains('\n')) {
      final i = _rxBuffer.indexOf('\n');
      final line = _rxBuffer.substring(0, i).trim();
      _rxBuffer = _rxBuffer.substring(i + 1);
      if (line.isNotEmpty) _statusController.add(line);
    }
  }

  Future<void> sendCommand(String command) async {
    final characteristic = _rx;
    if (characteristic == null || !isConnected) return;
    await characteristic.write(utf8.encode('$command\n'), withoutResponse: false);
  }

  Future<void> sendCommands(List<String> commands) async {
    for (final command in commands) { await sendCommand(command); }
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel(); _notifySub = null;
    await _connectionSub?.cancel(); _connectionSub = null;
    final d = _device; _device = null; _rx = null; _tx = null;
    if (d != null) await d.disconnect();
    _setState(BtConnectionState.disconnected);
  }

  Future<void> reconnect() async {
    final d = connectedDevice;
    if (d == null) return;
    await disconnect();
    await connect(d);
  }

  void dispose() {
    _scanSub?.cancel(); _notifySub?.cancel(); _connectionSub?.cancel();
    _device?.disconnect();
    _stateController.close(); _statusController.close(); _devicesController.close();
  }
}
