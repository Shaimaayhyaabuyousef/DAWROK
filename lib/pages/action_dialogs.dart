import 'dart:async';

import 'package:flutter/material.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
/// One look for every "are you sure?" question and every success message in
/// the app: a centred card, blue for a normal action, red for one that
/// removes or cancels something, and green for success.
Color get _blue => ac(Color(0xFF2196F3));
Color get _red => ac(Color(0xFFE53935));
Color get successGreen => ac(Color(0xFF2E7D32));
Color get _successSoft => bg(Color(0xFFE8F5E9));
Color get _ink => fg(Color(0xFF0F1E33));
Color get _muted => fg(Color(0xFF5B6B82));

/// Asks before an action. Returns true only when the user taps confirm;
/// cancelling, tapping outside or the back button all return false.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = 'Confirm',
  String cancelLabel = 'Cancel',
  IconData icon = Icons.help_outline_rounded,
  bool destructive = false,
}) async {
  final color = destructive ? _red : _blue;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
      backgroundColor: bg(Colors.white),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: color, size: 36),
              ),
              const SizedBox(height: 16),
              Text(
                tr(title),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              if (message != null && message.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  tr(message),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 14.5, height: 1.5),
                ),
              ],
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(c, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _muted,
                          side: BorderSide(color: bd(Color(0xFFD5DEE9))),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          tr(cancelLabel),
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: FilledButton(
                        onPressed: () => Navigator.pop(c, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: fg(Colors.white),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          tr(confirmLabel),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
  return ok ?? false;
}

/// A centred success message with a green check. It closes by itself after
/// a short moment, or earlier when tapped.
Future<void> showSuccess(
  BuildContext context,
  String message, {
  String? detail,
  Duration stay = const Duration(milliseconds: 1700),
}) async {
  if (!context.mounted) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  var open = true;
  final timer = Timer(stay, () {
    if (open && navigator.mounted) navigator.pop();
  });
  await showGeneralDialog<void>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: tr('Close'),
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (c, a1, a2) => Center(
      child: GestureDetector(
        onTap: () => Navigator.of(c).pop(),
        child: Material(
          color: bg(Colors.white),
          borderRadius: BorderRadius.circular(26),
          child: Container(
            width: 300,
            padding: const EdgeInsets.fromLTRB(24, 30, 24, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0.4, end: 1),
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.elasticOut,
                  builder: (_, s, child) => Transform.scale(scale: s, child: child),
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: _successSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: CircleAvatar(
                        radius: 30,
                        backgroundColor: successGreen,
                        child: Icon(Icons.check_rounded, color: fg(Colors.white), size: 38),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  tr(message),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: successGreen,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                  ),
                ),
                if (detail != null && detail.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    tr(detail),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _muted, fontSize: 14, height: 1.5),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (c, a, a2, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(begin: 0.92, end: 1.0).animate(
          CurvedAnimation(parent: a, curve: Curves.easeOutCubic),
        ),
        child: child,
      ),
    ),
  );
  open = false;
  timer.cancel();
}
