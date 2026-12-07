import 'package:flutter/material.dart';
import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';

import '../services/booking_service.dart';
import '../services/facility_time.dart';

Color get _blue => ac(const Color(0xFF008DD2));
Color get _ink => fg(const Color(0xFF141C2F));
Color get _muted => fg(const Color(0xFF687B96));

/// "h:mm AM" in the facility's time.
String arrivalClock(DateTime t) {
  final w = FacilityTime.wall(t);
  final h = w.hour % 12 == 0 ? 12 : w.hour % 12;
  return '${h.toString().padLeft(2, '0')}:${w.minute.toString().padLeft(2, '0')} ${tr(w.hour < 12 ? 'AM' : 'PM')}';
}

/// Lets the citizen pick when to arrive: the earliest window (chosen by
/// default) or any later window that still has places. Returns the chosen
/// window's start, or null when the citizen backs out.
Future<DateTime?> showArrivalTimeSheet(
  BuildContext context, {
  required List<WindowOption> options,
  required int arrivalMinutes,
  required int noticeMinutes,
  required String dayLabel,
}) {
  return showModalBottomSheet<DateTime>(
    context: context,
    isScrollControlled: true,
    backgroundColor: bg(Colors.white),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => _ArrivalTimeSheet(
      options: options,
      arrivalMinutes: arrivalMinutes,
      noticeMinutes: noticeMinutes,
      dayLabel: dayLabel,
    ),
  );
}

class _ArrivalTimeSheet extends StatefulWidget {
  const _ArrivalTimeSheet({
    required this.options,
    required this.arrivalMinutes,
    required this.noticeMinutes,
    required this.dayLabel,
  });
  final List<WindowOption> options;
  final int arrivalMinutes, noticeMinutes;
  final String dayLabel;

  @override
  State<_ArrivalTimeSheet> createState() => _ArrivalTimeSheetState();
}

class _ArrivalTimeSheetState extends State<_ArrivalTimeSheet> {
  late DateTime _chosen = widget.options.first.slot;
  bool _other = false;

  String _range(DateTime t) =>
      '${arrivalClock(t)} – ${arrivalClock(t.add(Duration(minutes: widget.arrivalMinutes)))}';

  @override
  Widget build(BuildContext context) {
    final first = widget.options.first;
    final later = widget.options.skip(1).toList();
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.85),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: bd(const Color(0xFFDCE3EC)),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(tr('When will you arrive?'),
                  style: TextStyle(color: _ink, fontSize: 19, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                tr('${widget.dayLabel} · The earliest time is at least ${widget.noticeMinutes} minutes from now.'),
                style: TextStyle(color: _muted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 16),
              _choice(
                selected: !_other,
                title: tr('Earliest time'),
                subtitle: _range(first.slot),
                icon: Icons.bolt_rounded,
                onTap: () => setState(() {
                  _other = false;
                  _chosen = first.slot;
                }),
              ),
              if (later.isNotEmpty) ...[
                const SizedBox(height: 10),
                _choice(
                  selected: _other,
                  title: tr('Choose another time'),
                  subtitle: _other ? _range(_chosen) : tr('${later.length} times available'),
                  icon: Icons.schedule_rounded,
                  onTap: () => setState(() {
                    _other = true;
                    if (_chosen == first.slot) _chosen = later.first.slot;
                  }),
                ),
                if (_other) ...[
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final o in later) _slotChip(o),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: ElevatedButton.icon(
                  icon: const Icon(Icons.event_available_rounded),
                  label: Text(tr('Confirm booking'),
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _blue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                  ),
                  onPressed: () => Navigator.pop(context, _chosen),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _choice({
    required bool selected,
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? _blue.withValues(alpha: 0.08) : bg(const Color(0xFFF7F9FC)),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? _blue : bd(const Color(0xFFE3E9F0)), width: selected ? 1.6 : 1),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? _blue : _muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: TextStyle(color: _muted, fontSize: 13)),
                ],
              ),
            ),
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? _blue : _muted),
          ],
        ),
      ),
    );
  }

  Widget _slotChip(WindowOption o) {
    final on = _chosen.isAtSameMomentAs(o.slot);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _chosen = o.slot),
      child: Container(
        width: 104,
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
        decoration: BoxDecoration(
          color: on ? _blue : bg(Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? _blue : bd(const Color(0xFFDCE3EC))),
        ),
        child: Column(
          children: [
            Text(arrivalClock(o.slot),
                style: TextStyle(
                    color: on ? Colors.white : _ink, fontSize: 14, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(tr('${o.left} left'),
                style: TextStyle(color: on ? Colors.white70 : _muted, fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}
