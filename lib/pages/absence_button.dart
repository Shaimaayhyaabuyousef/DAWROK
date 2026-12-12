import 'dart:async';

import 'package:flutter/material.dart';

import '../services/server_clock.dart';
import 'package:first_project/l10n/app_language.dart';

class AbsenceButton extends StatefulWidget {
  const AbsenceButton({
    super.key,
    required this.calledAt,
    required this.onAbsent,
    this.slotStart,
    this.arrivalMinutes = 30,
    this.graceMinutes = 10,
    this.onGraceOver,
  });
  final DateTime? calledAt;
  final VoidCallback? onAbsent;

  /// The visitor's arrival window; absence counts only after it and the
  /// grace minutes have passed.
  final DateTime? slotStart;
  final int arrivalMinutes, graceMinutes;

  /// Called once when the grace time ends without the visitor arriving.
  final VoidCallback? onGraceOver;

  /// When a called visitor who has not arrived may be marked absent.
  static DateTime? dueAt(DateTime? calledAt, DateTime? slotStart,
      int arrivalMinutes, int graceMinutes) {
    if (calledAt == null) return null;
    final afterCall = calledAt.add(Duration(minutes: graceMinutes));
    if (slotStart == null) return afterCall;
    final afterWindow =
        slotStart.add(Duration(minutes: arrivalMinutes + graceMinutes));
    return afterWindow.isAfter(afterCall) ? afterWindow : afterCall;
  }
  @override
  State<AbsenceButton> createState() => _AbsenceButtonState();
}

class _AbsenceButtonState extends State<AbsenceButton> {
  Timer? timer;
  bool synced = false;
  DateTime? _firedFor;
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> refresh() async {
    try {
      await ServerClock.now();
      if (mounted) setState(() => synced = true);
    } catch (_) {
      if (mounted)
        Future<void>.delayed(const Duration(seconds: 10), () {
          if (mounted) refresh();
        });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final due = AbsenceButton.dueAt(widget.calledAt, widget.slotStart,
        widget.arrivalMinutes, widget.graceMinutes);
    final seconds = due == null
        ? 0
        : (due.difference(ServerClock.estimate).inMilliseconds / 1000).ceil();
    // A couple of seconds past the deadline, so the server agrees.
    if (due != null && synced && seconds <= -3 && widget.onAbsent != null &&
        widget.onGraceOver != null && _firedFor != widget.calledAt) {
      _firedFor = widget.calledAt;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onGraceOver!();
      });
    }
    return OutlinedButton(
      onPressed: due != null && synced && seconds <= 0 ? widget.onAbsent : null,
      child: Text(
        tr(seconds > 0 && widget.onAbsent != null
            ? '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}'
            : 'Absent'),
      ),
    );
  }
}
