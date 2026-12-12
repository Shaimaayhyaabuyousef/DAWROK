import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:first_project/l10n/app_language.dart';

import '../services/card_number_reader.dart';

/// The result of the camera screen: the card cropped to the frame (JPEG) and
/// the ID number Google ML Kit read on it, when it read exactly one.
typedef IdCardShot = ({Uint8List image, String? number});

/// Photographs the ID card inside the app, with a card-shaped frame.
///
/// While the card is held in the frame, Google ML Kit (on the device) reads
/// the camera picture a few times per second. It guides the user and takes
/// the photo by itself once it has read the same nine-digit number twice in
/// a row. The button still takes the photo by hand.
///
/// Staying inside the app matters: Google's document scanner opened another
/// app, and Android could close DAWROK meanwhile.
class IdCardCameraScreen extends StatefulWidget {
  const IdCardCameraScreen({super.key});

  @override
  State<IdCardCameraScreen> createState() => _IdCardCameraScreenState();
}

/// Palestinian ID cards are ID-1 size: 85.6 × 54 mm.
const double idCardAspect = 85.6 / 54;
const double _frameWidth = 0.9; // of the preview width

enum _Hint { place, closer, steady, reading }

class _IdCardCameraScreenState extends State<IdCardCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  Future<void>? _opening;
  String? _error;
  bool _capturing = false;
  bool _torch = false;

  final _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  bool _analysing = false;
  bool _streaming = false;
  DateTime _lastAnalysis = DateTime.fromMillisecondsSinceEpoch(0);
  String? _candidate;
  _Hint _hint = _Hint.place;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _open();
  }

  Future<void> _open() => _opening ??= _openCamera().whenComplete(() => _opening = null);

  Future<void> _openCamera() async {
    if (_camera != null) return;
    if (mounted) setState(() => _error = null);
    CameraController? camera;
    try {
      final cameras = await availableCameras().timeout(const Duration(seconds: 8));
      if (cameras.isEmpty) throw StateError('no camera');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      camera = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await camera.initialize().timeout(const Duration(seconds: 12));
      for (final step in <Future<void> Function()>[
        () => camera!.lockCaptureOrientation(DeviceOrientation.portraitUp),
        () => camera!.setFlashMode(FlashMode.off),
        () => camera!.setFocusMode(FocusMode.auto),
      ]) {
        try {
          await step();
        } catch (e) {
          debugPrint('[ID camera] optional setting skipped: $e');
        }
      }
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _torch = false;
        _candidate = null;
        _hint = _Hint.place;
      });
      await _startStream();
    } catch (e) {
      debugPrint('[ID camera] open failed: $e');
      await camera?.dispose();
      if (!mounted) return;
      final denied = e is CameraException &&
          (e.code == 'CameraAccessDenied' ||
              e.code == 'CameraAccessDeniedWithoutPrompt' ||
              e.code == 'CameraAccessRestricted');
      setState(() => _error = denied
          ? 'Allow camera access in the phone settings, then try again.'
          : 'The camera could not be opened. Please try again.');
    }
  }

  Future<void> _startStream() async {
    final camera = _camera;
    if (camera == null || _streaming) return;
    try {
      await camera.startImageStream(_onFrame);
      _streaming = true;
    } catch (e) {
      // Live reading is a help, not a requirement: the button still works.
      debugPrint('[ID camera] live reading unavailable: $e');
    }
  }

  Future<void> _stopStream() async {
    final camera = _camera;
    if (camera == null || !_streaming) return;
    _streaming = false;
    try {
      await camera.stopImageStream();
    } catch (_) {}
  }

  Future<void> _onFrame(CameraImage frame) async {
    final now = DateTime.now();
    if (_analysing || _capturing || now.difference(_lastAnalysis) < const Duration(milliseconds: 450)) {
      return;
    }
    final camera = _camera;
    final input = camera == null ? null : _inputImage(frame, camera.description);
    if (input == null) return;
    _analysing = true;
    _lastAnalysis = now;
    try {
      final text = await _recognizer.processImage(input);
      if (!mounted || _capturing) return;
      final lines = recognizedLines(text).toList();
      final numbers = nineDigitNumbers(lines);
      if (numbers.length == 1) {
        final number = numbers.single;
        if (number == _candidate) {
          _candidate = null;
          setState(() => _hint = _Hint.reading);
          unawaited(_capture(autoNumber: number));
          return;
        }
        _candidate = number;
        setState(() => _hint = _Hint.steady);
      } else {
        _candidate = null;
        final hint = lines.isEmpty ? _Hint.place : _Hint.closer;
        if (hint != _hint) setState(() => _hint = hint);
      }
    } catch (e) {
      debugPrint('[ID camera] live reading failed: $e');
    } finally {
      _analysing = false;
    }
  }

  /// Camera frame → ML Kit input (Android NV21 / iOS BGRA, one plane).
  InputImage? _inputImage(CameraImage frame, CameraDescription description) {
    final rotation = InputImageRotationValue.fromRawValue(description.sensorOrientation);
    final format = InputImageFormatValue.fromRawValue(frame.format.raw);
    if (rotation == null || format == null || frame.planes.length != 1) return null;
    final plane = frame.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
        size: Size(frame.width.toDouble(), frame.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      final camera = _camera;
      if (camera != null && !_capturing) {
        _camera = null;
        _streaming = false;
        camera.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed && _camera == null && !_capturing) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    _recognizer.close();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      await camera.setFlashMode(_torch ? FlashMode.off : FlashMode.torch);
      setState(() => _torch = !_torch);
    } catch (_) {}
  }

  Future<void> _capture({String? autoNumber}) async {
    final camera = _camera;
    if (camera == null || _capturing || !camera.value.isInitialized) return;
    setState(() => _capturing = true);
    try {
      await _stopStream();
      final shot = await camera.takePicture().timeout(const Duration(seconds: 12));
      final bytes = await shot.readAsBytes();
      final previewAspect = 1 / camera.value.aspectRatio;
      final results = await Future.wait<Object?>([
        compute(cropToCardFrame, (bytes: bytes, previewAspect: previewAspect))
            .timeout(const Duration(seconds: 20)),
        // Read the number again on the full-resolution photo.
        readCardNumberFromFile(shot.path),
      ]);
      if (!mounted) return;
      final card = results[0] as Uint8List;
      final number = (results[1] as String?) ?? autoNumber;
      Navigator.of(context).pop<IdCardShot>((image: card, number: number));
    } catch (e) {
      debugPrint('[ID camera] capture failed: $e');
      if (!mounted) return;
      setState(() {
        _capturing = false;
        _hint = _Hint.place;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Could not take the photo. Please try again.'))),
      );
      await _startStream();
    }
  }

  String get _hintText => switch (_hint) {
    _Hint.place => 'Place the front of the card inside the frame, in good light and without glare.',
    _Hint.closer => 'Move the card closer so the ID number is clear.',
    _Hint.steady => 'Hold steady…',
    _Hint.reading => 'Number read. Taking the photo…',
  };

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
    final ready = camera != null && camera.value.isInitialized;
    final good = _hint == _Hint.steady || _hint == _Hint.reading;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 4, 8, 0),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                    tooltip: tr('Close'),
                  ),
                  Expanded(
                    child: Text(
                      tr('Scan ID card'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: ready ? _toggleTorch : null,
                    icon: Icon(
                      _torch ? Icons.flash_on_rounded : Icons.flash_off_rounded,
                      color: Colors.white,
                    ),
                    tooltip: tr('Light'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: !ready
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: _error == null
                            ? const CircularProgressIndicator(color: Colors.white)
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    tr(_error!),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white, fontSize: 15),
                                  ),
                                  const SizedBox(height: 14),
                                  OutlinedButton(
                                    onPressed: _open,
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      side: const BorderSide(color: Colors.white54),
                                    ),
                                    child: Text(tr('Try again')),
                                  ),
                                ],
                              ),
                      )
                    : AspectRatio(
                        aspectRatio: 1 / camera.value.aspectRatio,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CameraPreview(camera),
                            CustomPaint(painter: _CardFramePainter(good: good)),
                            if (_capturing)
                              const ColoredBox(
                                color: Colors.black45,
                                child: Center(
                                  child: CircularProgressIndicator(color: Colors.white),
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 10, 24, 6),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Text(
                  tr(_hintText),
                  key: ValueKey(_hint),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: good ? const Color(0xFF81C784) : Colors.white,
                    fontSize: 14.5,
                    height: 1.5,
                    fontWeight: good ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 18),
              child: Semantics(
                button: true,
                label: tr('Take photo'),
                child: GestureDetector(
                  onTap: ready ? () => _capture() : null,
                  child: Container(
                    width: 76,
                    height: 76,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 4),
                    ),
                    padding: const EdgeInsets.all(5),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: !ready || _capturing ? Colors.white38 : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The card frame inside a preview box of [box] size.
Rect cardFrame(Size box) {
  final w = box.width * _frameWidth;
  final h = w / idCardAspect;
  return Rect.fromCenter(center: box.center(Offset.zero), width: w, height: h);
}

class _CardFramePainter extends CustomPainter {
  const _CardFramePainter({required this.good});
  final bool good;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = cardFrame(size);
    final hole = RRect.fromRectAndRadius(frame, const Radius.circular(16));
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(hole),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = good ? 4 : 3
        ..color = good ? const Color(0xFF43A047) : const Color(0xFF64B5F6),
    );
  }

  @override
  bool shouldRepaint(covariant _CardFramePainter old) => old.good != good;
}

/// Crops a photo to the card frame shown on the preview. Runs in an isolate.
///
/// [previewAspect] is width / height of the preview box. If the photo has a
/// slightly different shape, the preview shows its centre, so the same
/// centre region is used here.
Uint8List cropToCardFrame(({Uint8List bytes, double previewAspect}) input) {
  final decoded = img.decodeImage(input.bytes);
  if (decoded == null) throw StateError('Unable to read the photo');
  var photo = img.bakeOrientation(decoded);
  // The preview is portrait. A landscape photo is turned to match it.
  if (photo.width > photo.height) photo = img.copyRotate(photo, angle: 90);
  final pa = input.previewAspect;
  final ia = photo.width / photo.height;
  double vx = 0, vy = 0, vw = photo.width.toDouble(), vh = photo.height.toDouble();
  if (ia > pa) {
    vw = photo.height * pa;
    vx = (photo.width - vw) / 2;
  } else if (ia < pa) {
    vh = photo.width / pa;
    vy = (photo.height - vh) / 2;
  }
  // A small margin keeps the card edges even if the hand moved slightly.
  final frame = cardFrame(Size(vw, vh)).inflate(vw * 0.02);
  final x = (vx + frame.left).round().clamp(0, photo.width - 1);
  final y = (vy + frame.top).round().clamp(0, photo.height - 1);
  final w = frame.width.round().clamp(1, photo.width - x);
  final h = frame.height.round().clamp(1, photo.height - y);
  var card = img.copyCrop(photo, x: x, y: y, width: w, height: h);
  // The on-device reader needs no more than this; smaller is faster.
  if (card.width > 1400) card = img.copyResize(card, width: 1400);
  return Uint8List.fromList(img.encodeJpg(card, quality: 92));
}
