import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:first_project/l10n/app_language.dart';

import 'queue_booking.dart';
import '../services/booking_waitlist.dart';

import 'package:first_project/theme/app_theme.dart';
/// Shows the citizen's turn alerts above every screen: when a window calls
/// their ticket, and when only a few people are ahead of them.
class TurnAlertHost extends StatefulWidget {
  const TurnAlertHost({super.key, required this.child});
  final Widget child;

  @override
  State<TurnAlertHost> createState() => _TurnAlertHostState();
}

class _TurnAlertHostState extends State<TurnAlertHost> {
  // Created only when Firebase is ready (widget tests run without it).
  QueueBookingStore? _store;
  TurnAlert? _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    if (Firebase.apps.isNotEmpty) {
      _store = QueueBookingStore.instance..alert.addListener(_onAlert);
      BookingWaitlist.instance.freed.addListener(_onFreed);
    }
  }

  @override
  void dispose() {
    _store?.alert.removeListener(_onAlert);
    if (_store != null) BookingWaitlist.instance.freed.removeListener(_onFreed);
    _hide?.cancel();
    super.dispose();
  }

  void _onFreed() {
    final e = BookingWaitlist.instance.freed.value;
    if (e == null) return;
    _store?.alert.value = TurnAlert(
      ticketId: '${e.queueId}/${e.dayKey}',
      called: false,
      windowNumber: null,
      facilityName: e.service,
      kind: TurnAlertKind.spotFree,
    );
  }

  void _onAlert() {
    final a = _store?.alert.value;
    if (a == null) return;
    HapticFeedback.heavyImpact();
    SystemSound.play(SystemSoundType.alert);
    setState(() => _shown = a);
    _hide?.cancel();
    // A call stays until dismissed; a "near" reminder hides by itself.
    if (!a.called) {
      _hide = Timer(const Duration(seconds: 12), _dismiss);
    }
  }

  void _dismiss() {
    if (mounted) setState(() => _shown = null);
  }

  @override
  Widget build(BuildContext context) {
    final a = _shown;
    return Stack(
      children: [
        widget.child,
        PositionedDirectional(
          top: 0,
          start: 0,
          end: 0,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: a == null ? const SizedBox.shrink() : _card(a),
          ),
        ),
      ],
    );
  }

  Widget _card(TurnAlert a) {
    final window = a.windowNumber;
    final where = (a.floor.isEmpty ? '' : ' · ${a.floor}') +
        (a.facilityName.isEmpty ? '' : ' · ${a.facilityName}');
    final title = switch (a.kind) {
      TurnAlertKind.called => tr("It's your turn"),
      TurnAlertKind.near => tr('Your turn is near'),
      TurnAlertKind.postponed => tr('Your turn was postponed'),
      TurnAlertKind.delayed => tr('The queue is running late'),
      TurnAlertKind.spotFree => tr('A place is free'),
    };
    final body = switch (a.kind) {
      TurnAlertKind.called => (window == null || window == 0
              ? tr('Go to the service point now.')
              : tr('Go to window $window now.')) +
          where,
      TurnAlertKind.near =>
        tr('Only a few people are ahead of you. Make your way to the facility.') +
            where,
      TurnAlertKind.postponed => (a.value == null
              ? tr('Your ticket moved to the end of the queue.')
              : tr('Your ticket moved to the end of the queue. Your new number is ${a.value}.')) +
          where,
      TurnAlertKind.delayed =>
        tr('Your turn is expected about ${a.value} minutes after your arrival time.') +
            where,
      TurnAlertKind.spotFree =>
        tr('Someone cancelled. Book now before the place is taken.') + where,
    };
    return SafeArea(
      key: ValueKey('${a.ticketId}${a.kind.name}'),
      bottom: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 14, 0),
        child: Material(
          color: a.called ? bg(Color(0xFF2196F3)) : bg(Colors.white),
          elevation: 8,
          shadowColor: const Color(0x332196F3),
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 6, 14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: a.called
                        ? bg(Colors.white).withValues(alpha: 0.2)
                        : bg(Color(0xFFE3F2FD)),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    switch (a.kind) {
                      TurnAlertKind.called => Icons.notifications_active_rounded,
                      TurnAlertKind.near => Icons.hourglass_bottom_rounded,
                      TurnAlertKind.postponed => Icons.update_rounded,
                      TurnAlertKind.delayed => Icons.schedule_rounded,
                      TurnAlertKind.spotFree => Icons.event_available_rounded,
                    },
                    color: a.called ? fg(Colors.white) : fg(Color(0xFF2196F3)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: a.called ? fg(Colors.white) : fg(Color(0xFF0F1E33)),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        body,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.35,
                          color: a.called
                              ? fg(Colors.white).withValues(alpha: 0.92)
                              : fg(Color(0xFF5B6B82)),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  // No tooltip: this banner sits above the Navigator's Overlay.
                  onPressed: _dismiss,
                  icon: Icon(
                    Icons.close_rounded,
                    color: a.called ? fg(Colors.white) : fg(Color(0xFF5B6B82)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
