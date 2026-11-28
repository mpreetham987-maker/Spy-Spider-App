import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';

/// A single detected object, in normalized (0.0-1.0) coordinates so
/// the UI can scale it to whatever size the camera preview renders
/// at, regardless of the source frame's native resolution.
class Detection {
  const Detection({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.label,
    required this.confidence,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final String label;
  final double confidence;
}

/// Runs real on-device object detection (Google ML Kit) against each
/// decoded ESP32-CAM JPEG frame. This is genuine inference — bounding
/// boxes and labels come directly from the model's output on the
/// actual frame bytes, never simulated, randomized, or hardcoded.
///
/// Detection runs fully on-device: no frame is ever uploaded anywhere.
class AiDetectionService {
  AiDetectionService()
      : _detector = ObjectDetector(
          options: ObjectDetectorOptions(
            mode: DetectionMode.single,
            classifyObjects: true,
            multipleObjects: true,
          ),
        );

  final ObjectDetector _detector;
  bool _busy = false;

  /// Whether inference is currently running on a previous frame. The
  /// caller should skip calling [detect] again until this is false, so
  /// frames are dropped rather than queued when the model can't keep
  /// up with the stream's actual frame rate.
  bool get isBusy => _busy;

  /// Runs detection on a single decoded JPEG frame ([jpegBytes] — the
  /// exact bytes [MjpegStreamView] decoded from the live ESP32-CAM
  /// stream). Returns real detections in normalized coordinates, or an
  /// empty list if the frame couldn't be decoded or nothing was found.
  Future<List<Detection>> detect(Uint8List jpegBytes) async {
    if (_busy) return const [];
    _busy = true;
    try {
      // ML Kit expects raw pixels, not compressed JPEG bytes. Decode
      // the frame to RGBA, then convert to the platform's supported
      // byte format: BGRA8888 on iOS or NV21 on Android.
      final codec = await ui.instantiateImageCodec(jpegBytes);
      final frame = await codec.getNextFrame();
      final width = frame.image.width;
      final height = frame.image.height;
      final rgba = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      if (rgba == null) return const [];

      final rawRgba = rgba.buffer.asUint8List(rgba.offsetInBytes, rgba.lengthInBytes);
      final Uint8List inputBytes;
      final InputImageFormat inputFormat;
      final int bytesPerRow;

      if (Platform.isIOS) {
        // ML Kit's iOS bridge accepts BGRA8888. Flutter decoded this
        // frame as RGBA, so swap red/blue before passing the byte buffer.
        inputBytes = _rgbaToBgra(rawRgba);
        inputFormat = InputImageFormat.bgra8888;
        bytesPerRow = width * 4;
      } else {
        inputBytes = _rgbaToNv21(rawRgba, width, height);
        inputFormat = InputImageFormat.nv21;
        bytesPerRow = width;
      }

      final input = InputImage.fromBytes(
        bytes: inputBytes,
        metadata: InputImageMetadata(
          size: ui.Size(width.toDouble(), height.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: inputFormat,
          bytesPerRow: bytesPerRow,
        ),
      );

      final results = await _detector.processImage(input);
      return results.map((obj) {
        final box = obj.boundingBox;
        final best = obj.labels.isNotEmpty ? obj.labels.first : null;
        return Detection(
          left: (box.left / width).clamp(0.0, 1.0).toDouble(),
          top: (box.top / height).clamp(0.0, 1.0).toDouble(),
          width: (box.width / width).clamp(0.0, 1.0).toDouble(),
          height: (box.height / height).clamp(0.0, 1.0).toDouble(),
          label: best?.text ?? 'Object',
          confidence: best?.confidence ?? 0.0,
        );
      }).toList();
    } catch (_) {
      // A malformed or partial JPEG frame (possible on a lossy Wi-Fi
      // link) should not crash detection — just skip that frame.
      return const [];
    } finally {
      _busy = false;
    }
  }

  /// Converts decoded RGBA pixels to BGRA for the iOS ML Kit bridge.
  Uint8List _rgbaToBgra(Uint8List rgba) {
    final bgra = Uint8List(rgba.length);
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      bgra[i] = rgba[i + 2];
      bgra[i + 1] = rgba[i + 1];
      bgra[i + 2] = rgba[i];
      bgra[i + 3] = rgba[i + 3];
    }
    return bgra;
  }

  /// Converts real decoded RGBA pixels to real NV21 (Y plane followed
  /// by interleaved VU), the Android ML Kit byte format. Standard
  /// BT.601 luma/chroma coefficients.
  Uint8List _rgbaToNv21(Uint8List rgba, int width, int height) {
    final frameSize = width * height;
    final nv21 = Uint8List(frameSize + (frameSize ~/ 2));

    int yIndex = 0;
    int uvIndex = frameSize;

    for (int j = 0; j < height; j++) {
      for (int i = 0; i < width; i++) {
        final rgbaIndex = (j * width + i) * 4;
        final r = rgba[rgbaIndex];
        final g = rgba[rgbaIndex + 1];
        final b = rgba[rgbaIndex + 2];

        final y = ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16;
        nv21[yIndex++] = y.clamp(0, 255).toInt();

        if (j % 2 == 0 && i % 2 == 0) {
          final u = ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128;
          final v = ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128;
          nv21[uvIndex++] = v.clamp(0, 255).toInt();
          nv21[uvIndex++] = u.clamp(0, 255).toInt();
        }
      }
    }
    return nv21;
  }

  Future<void> dispose() => _detector.close();
}
