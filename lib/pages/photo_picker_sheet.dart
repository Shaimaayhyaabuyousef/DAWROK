import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/services/profile_photo.dart';
import 'package:first_project/theme/app_theme.dart';
import 'action_dialogs.dart';

Color get _blue => ac(const Color(0xFF2196F3));
Color get _ink => fg(const Color(0xFF182235));
Color get _red => fg(const Color(0xFFF04438));

/// Asks how to change a photo, then saves or removes it.
///
/// Returns true when something changed. [busy] is told while it is saving.
Future<bool> changePhoto(
  BuildContext context, {
  required bool hasPhoto,
  required Future<void> Function(Uint8List bytes) save,
  required Future<void> Function() remove,
  ValueChanged<bool>? busy,
  String title = 'Profile photo',
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: bg(Colors.white),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr(title), textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600,
                  color: _ink)),
            ),
            if (!kIsWeb)
              _option(c, 'camera', Icons.photo_camera_outlined, 'Take a photo'),
            _option(c, 'gallery', Icons.photo_library_outlined,
                'Choose from gallery'),
            if (hasPhoto)
              _option(c, 'remove', Icons.delete_outline_rounded,
                  'Remove photo', destructive: true),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;
  void say(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(tr(m))));
  try {
    if (choice == 'remove') {
      if (!await confirmAction(context, title: 'Remove photo?',
          icon: Icons.delete_outline_rounded, destructive: true,
          confirmLabel: 'Remove')) {
        return false;
      }
      busy?.call(true);
      await remove();
      if (context.mounted) say('Photo removed');
      return true;
    }
    final bytes = await ProfilePhoto.instance.pick(
      choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
    );
    if (bytes == null) return false;
    busy?.call(true);
    await save(bytes);
    if (context.mounted) say('Photo updated');
    return true;
  } catch (e) {
    debugPrint('Photo change failed: $e');
    if (context.mounted) {
      final text = e.toString();
      say(text.contains('permission-denied')
          ? 'Photo could not be saved. Please try again later.'
          : text.startsWith('Bad state: ')
              ? text.replaceFirst('Bad state: ', '')
              : 'Unable to change the photo. Check your connection and try again.');
    }
    return false;
  } finally {
    busy?.call(false);
  }
}

Widget _option(BuildContext c, String value, IconData icon, String label,
        {bool destructive = false}) =>
    ListTile(
      key: ValueKey('photo-$value'),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: (destructive ? _red : _blue).withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: destructive ? _red : _blue, size: 22),
      ),
      title: Text(tr(label), style: TextStyle(fontSize: 15.5,
        color: destructive ? _red : _ink)),
      onTap: () => Navigator.pop(c, value),
    );

/// A facility's logo when it has one, otherwise [fallback].
class FacilityLogo extends StatelessWidget {
  final String? facilityId;
  final double size;
  final double radius;
  final Widget fallback;

  /// Space after the logo, only when there is one.
  final double gap;

  const FacilityLogo({
    super.key,
    required this.facilityId,
    required this.fallback,
    this.size = 50,
    this.radius = 12,
    this.gap = 0,
  });

  @override
  Widget build(BuildContext context) {
    final fid = facilityId;
    if (fid == null || fid.isEmpty) return fallback;
    return ValueListenableBuilder<int>(
      valueListenable: ProfilePhoto.instance.logoChanged,
      builder: (context, _, __) => FutureBuilder<Uint8List?>(
        future: ProfilePhoto.instance.facilityLogo(fid),
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) return fallback;
          final logo = ClipRRect(
            borderRadius: BorderRadius.circular(radius),
            child: Image.memory(bytes, width: size, height: size,
                fit: BoxFit.cover, gaplessPlayback: true),
          );
          return gap == 0
              ? logo
              : Padding(
                  padding: EdgeInsetsDirectional.only(end: gap),
                  child: logo,
                );
        },
      ),
    );
  }
}
