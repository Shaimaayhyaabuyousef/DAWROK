import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:first_project/l10n/app_language.dart';

/// Takes a photo of the ID card inside the app, with a card-shaped frame.
///
/// The card used to be scanned with Google's document scanner, which opens
/// a separate app. While it was open Android could close DAWROK to free
/// memory, and the user came back to the login screen. Staying in the app
/// avoids that. Pops with the card cropped to the frame (JPEG), or null.
class IdCardCameraScreen extends StatefulWidget {
  const IdCardCameraScreen({super.key});

  @override
  State<IdCardCameraScreen> createState() => _IdCardCameraScreenState();
}

/// Palestinian ID cards are ID-1 size: 85.6 × 54 mm.
const double idCardAspect = 85.6 / 54;
const double _frameWidth = 0.9; // of the preview width

class _IdCardCameraScreenState extends State<IdCardCameraScreen>
    with WidgetsBindingObserver {
  CameraController? _camera;
  String? _error;
  bool _capturing = false;
  bool _torch = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _open();
  }

  Future<void> _open() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw CameraException('none', 'No camera');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final camera = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await camera.initialize();
      await camera.lockCaptureOrientation(DeviceOrientation.portraitUp);
      try {
        await camera.setFlashMode(FlashMode.off);
        await camera.setFocusMode(FocusMode.auto);
      } catch (_) {}
      if (!mounted) {
        await camera.dispose();
        return;
      }
      setState(() {
        _camera = camera;
        _error = null;
        _torch = false;
      });
    } on CameraException catch (e) {
      if (mounted) {
        setState(() => _error = e.code == 'CameraAccessDenied' ||
                e.code == 'CameraAccessDeniedWithoutPrompt'
            ? 'Allow camera access in the phone settings, then try again.'
            : 'The camera could not be opened. Please try again.');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final camera = _camera;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (camera != null) {
        _camera = null;
        camera.dispose();
        if (mounted) setState(() {});
      }
    } else if (state == AppLifecycleState.resumed && camera == null) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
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

  Future<void> _capture() async {
    final camera = _camera;
    if (camera == null || _capturing || !camera.value.isInitialized) return;
    setState(() => _capturing = true);
    try {
      if (_torch) {
        // Keep the light steady instead of a separate flash.
        await camera.setFlashMode(FlashMode.torch);
      }
      final shot = await camera.takePicture();
      final bytes = await shot.readAsBytes();
      final card = await compute(
        cropToCardFrame,
        (bytes: bytes, previewAspect: 1 / camera.value.aspectRatio),
      );
      if (!mounted) return;
      Navigator.of(context).pop(card);
    } catch (e) {
      debugPrint('ID card capture failed: $e');
      if (mounted) {
        setState(() => _capturing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Could not take the photo. Please try again.'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = _camera;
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
                    onPressed: camera == null ? null : _toggleTorch,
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
                child: camera == null || !camera.value.isInitialized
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
                            const CustomPaint(painter: _CardFramePainter()),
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
              child: Text(
                tr('Place the front of the card inside the frame, in good light and without glare.'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 18),
              child: GestureDetector(
                onTap: _capture,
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
                      color: camera == null || _capturing
                          ? Colors.white38
                          : Colors.white,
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

/// The card frame as a fraction of the preview box.
Rect cardFrame(Size box) {
  final w = box.width * _frameWidth;
  final h = w / idCardAspect;
  return Rect.fromCenter(center: box.center(Offset.zero), width: w, height: h);
}

class _CardFramePainter extends CustomPainter {
  const _CardFramePainter();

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
        ..strokeWidth = 3
        ..color = const Color(0xFF64B5F6),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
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
  final card = img.copyCrop(photo, x: x, y: y, width: w, height: h);
  return Uint8List.fromList(img.encodeJpg(card, quality: 92));
}
