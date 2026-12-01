import 'dart:ui' as ui;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';

/// Saves a picture of the ticket card to the phone's gallery
/// (Pictures/DAWROK on Android). Where the gallery cannot be written
/// directly, it falls back to the system "save file" dialog.
class SaveTicketButton extends StatefulWidget {
  final GlobalKey cardKey;
  final String ticketNumber;

  const SaveTicketButton({
    super.key,
    required this.cardKey,
    required this.ticketNumber,
  });

  @override
  State<SaveTicketButton> createState() => _SaveTicketButtonState();
}

class _SaveTicketButtonState extends State<SaveTicketButton> {
  static const _gallery = MethodChannel('dawrok/gallery');
  static const _blue = Color(0xFF2196F3);
  bool _saving = false;

  /// The saved ticket is always the light design, also in dark mode.
  Future<Uint8List> _ticketPng() async {
    if (!AppTheme.isDark) return _drawTicketPng();
    void rebuild(Element el) {
      el.markNeedsBuild();
      el.visitChildren(rebuild);
    }
    final ctx = widget.cardKey.currentContext;
    AppTheme.forceLight = true;
    try {
      if (ctx is Element) rebuild(ctx);
      await WidgetsBinding.instance.endOfFrame;
      return await _drawTicketPng();
    } finally {
      AppTheme.forceLight = false;
      final again = widget.cardKey.currentContext;
      if (again is Element) rebuild(again);
    }
  }

  /// The card on a soft margin, so the saved picture looks like a ticket.
  Future<Uint8List> _drawTicketPng() async {
    final card =
        widget.cardKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    if (card == null) throw StateError('Ticket is unavailable');
    final image = await card.toImage(pixelRatio: 3);
    try {
      const pad = 54.0;
      final w = image.width + pad * 2, h = image.height + pad * 2;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = const Color(0xFFEEF5FD),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(pad, pad, image.width.toDouble(), image.height.toDouble()),
          const Radius.circular(42),
        ),
        Paint()..color = Colors.white,
      );
      canvas.drawImage(image, const Offset(pad, pad), Paint());
      final framed = await recorder.endRecording().toImage(w.round(), h.round());
      try {
        final data = await framed.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Unable to create ticket image');
        return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      } finally {
        framed.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final png = await _ticketPng();
      if (!mounted) return;
      final name =
          'DAWROK-ticket-${widget.ticketNumber.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.png';
      var inGallery = false;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          inGallery =
              await _gallery.invokeMethod<bool>('saveImage', {
                'bytes': png,
                'name': name,
              }) ??
              false;
        } on MissingPluginException {
          inGallery = false;
        } on PlatformException catch (e) {
          debugPrint('Gallery save failed, using the save dialog: ${e.code}');
          inGallery = false;
        }
      }
      if (!inGallery) {
        // Older Android versions and other platforms: let the user pick where.
        final path = await FilePicker.saveFile(
          dialogTitle: tr('Save Ticket'),
          fileName: name,
          mimeType: 'image/png',
          bytes: png,
        );
        if (path == null) return;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(inGallery ? 'Ticket saved to your gallery' : 'Ticket saved'),
            ),
          ),
        );
      }
    } catch (error, stack) {
      debugPrint('Ticket export failed: $error');
      debugPrintStack(stackTrace: stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Could not save the ticket. Please try again.')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 50,
    child: OutlinedButton.icon(
      onPressed: _saving ? null : _save,
      style: OutlinedButton.styleFrom(
        foregroundColor: _blue,
        side: const BorderSide(color: _blue, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        textStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
      ),
      icon: _saving
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            )
          : const Icon(Icons.download_rounded),
      label: Text(tr(_saving ? 'Saving…' : 'Save to Gallery')),
    ),
  );
}
