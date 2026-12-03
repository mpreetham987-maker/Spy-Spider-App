import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/services/camera_stream_service.dart';
import '../data/services/preferences_service.dart';

/// Exposes ESP32-CAM host reachability and actual decoded-frame activity.
class CameraProvider extends ChangeNotifier {
  CameraProvider(this._service, this._preferences) {
    _streamUrl = _preferences.cameraUrl;
    _service.updateStreamUrl(_streamUrl);
    _service.stateStream.listen((state) {
      _linkState = state;
      if (state != CameraLinkState.reachable) {
        _frameTimeout?.cancel();
        _frameTimeout = null;
        _isStreaming = false;
      }
      notifyListeners();
    });
    _service.latencyStream.listen((ms) {
      _latencyMs = ms;
      notifyListeners();
    });
  }

  final CameraStreamService _service;
  final PreferencesService _preferences;

  CameraLinkState _linkState = CameraLinkState.idle;
  int _latencyMs = -1;
  late String _streamUrl;
  bool _isStreaming = false;
  Timer? _frameTimeout;

  CameraLinkState get linkState => _linkState;
  bool get isReachable => _linkState == CameraLinkState.reachable;
  bool get isChecking => _linkState == CameraLinkState.connecting;
  bool get isUnreachable => _linkState == CameraLinkState.unreachable;
  bool get isStreaming => _isStreaming;
  int get latencyMs => _latencyMs;
  String get streamUrl => _streamUrl;

  /// Called only when the MJPEG widget extracts a complete JPEG frame.
  /// A feed is marked stale if no new frame arrives for three seconds.
  void reportFrameReceived() {
    if (!_isStreaming) {
      _isStreaming = true;
      notifyListeners();
    }
    _frameTimeout?.cancel();
    _frameTimeout = Timer(const Duration(seconds: 3), () {
      if (_isStreaming) {
        _isStreaming = false;
        notifyListeners();
      }
    });
  }

  Future<void> connect() async {
    await _service.connect();
  }

  void disconnect() {
    _frameTimeout?.cancel();
    _frameTimeout = null;
    _isStreaming = false;
    _service.disconnect();
  }

  Future<void> updateStreamUrl(String url) async {
    _streamUrl = url;
    _frameTimeout?.cancel();
    _frameTimeout = null;
    _isStreaming = false;
    _service.updateStreamUrl(url);
    await _preferences.setCameraUrl(url);
    notifyListeners();
  }

  @override
  void dispose() {
    _frameTimeout?.cancel();
    _service.dispose();
    super.dispose();
  }
}
