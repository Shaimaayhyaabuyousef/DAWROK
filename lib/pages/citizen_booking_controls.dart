import 'package:flutter/material.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
/// One service (queue) the citizen can book at a facility.
typedef ServiceOption = ({
  String id,
  String name,
  String hours,
  String? waiting,
  bool available,
  String? note,
  // What the facility wrote about the service, and what to bring.
  String? about,
  String? bring,
});

Color get _blue => ac(Color(0xFF2196F3));
Color get _ink => fg(Color(0xFF0F1E33));
Color get _muted => fg(Color(0xFF66758B));

/// Lets the citizen choose the service before booking. Every service of the
/// facility is shown as a card with its hours and whether a place is left
/// today, so the citizen decides where to book at a glance. A single
/// available service is chosen automatically.
class CitizenBookingControls extends StatelessWidget {
  final List<ServiceOption> services;
  final String? selected;
  final bool busy;
  final String reward;
  final ValueChanged<String?> onSelect;
  final ValueChanged<String> onConfirm;

  const CitizenBookingControls({
    super.key,
    required this.services,
    required this.selected,
    required this.busy,
    required this.reward,
    required this.onSelect,
    required this.onConfirm,
  });

  @override
  Widget build(BuildContext context) {
    final available = services.where((s) => s.available).toList();
    final chosen = available.any((s) => s.id == selected)
        ? selected
        : available.length == 1
        ? available.single.id
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (services.isNotEmpty) ...[
          Text(
            tr(services.length == 1 ? 'Service' : 'Choose the service you need'),
            style: TextStyle(
              color: _ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (services.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                tr('Each service has its own queue. Book the one that matches what you came for.'),
                style: TextStyle(color: _muted, fontSize: 13, height: 1.45),
              ),
            ),
          const SizedBox(height: 12),
          for (final s in services) ...[
            _ServiceTile(
              option: s,
              selected: s.id == chosen,
              onTap: busy || !s.available ? null : () => onSelect(s.id),
            ),
            const SizedBox(height: 10),
          ],
          if (reward != 'none')
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 8),
              child: Text(
                tr('${reward == 'extra' ? 'Extra reward place' : 'Priority within your time slot'} · 100 points. Returned if you cancel before being called or the facility cancels service.'),
              ),
            ),
          const SizedBox(height: 6),
        ],
        ElevatedButton.icon(
          onPressed: busy || chosen == null ? null : () => onConfirm(chosen),
          icon: const Icon(Icons.calendar_month_outlined, size: 22),
          label: Text(
            tr(busy
                ? 'Checking booking…'
                : chosen == null && available.length > 1
                ? 'Choose a service first'
                : 'Confirm Booking'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          style: ElevatedButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: bg(Color(0xFF49AAF2)),
            foregroundColor: fg(Colors.white),
            disabledBackgroundColor: bg(Color(0xFFADD8F7)),
            disabledForegroundColor: fg(Colors.white),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(17),
            ),
          ),
        ),
      ],
    );
  }
}

class _ServiceTile extends StatelessWidget {
  const _ServiceTile({required this.option, required this.selected, this.onTap});
  final ServiceOption option;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = option;
    final border = selected
        ? _blue
        : s.available
        ? ac(Color(0xFFDCE6F1))
        : ac(Color(0xFFEDF1F5));
    return Material(
      color: selected
          ? bg(Color(0xFFEAF5FE))
          : s.available
          ? bg(Colors.white)
          : bg(Color(0xFFF7F9FB)),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 2 : 1.2),
          ),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: s.available ? _blue : fg(Color(0xFFB8C4D2)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr(s.name),
                      style: TextStyle(
                        color: s.available ? _ink : _muted,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: [
                        _meta(Icons.schedule_rounded, s.hours),
                        if (s.waiting != null) _meta(Icons.hourglass_bottom_rounded, s.waiting!),
                      ],
                    ),
                    // The facility's own words, once the citizen picks it.
                    if (selected && (s.about ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          s.about!,
                          style: TextStyle(color: _ink, fontSize: 12.5, height: 1.5),
                        ),
                      ),
                    if (selected && (s.bring ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.badge_outlined, size: 15, color: _blue),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                '${tr('Bring:')} ${s.bring!}',
                                style: TextStyle(color: _ink, fontSize: 12.5, height: 1.5, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ],
                        ),
                      ),
                    // A long reason (such as when booking opens) reads
                    // better under the service than squeezed in the badge.
                    if (!s.available && _long(s.note))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          tr(s.note!),
                          style: TextStyle(color: fg(Color(0xFFB26A00)), fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: s.available ? bg(Color(0xFFE8F5E9)) : bg(Color(0xFFF1F3F6)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  tr(s.available
                      ? 'Available'
                      : _long(s.note) ? 'Unavailable' : s.note ?? 'Unavailable today'),
                  style: TextStyle(
                    color: s.available ? fg(Color(0xFF2E7D32)) : _muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static bool _long(String? note) => note != null && tr(note).length > 22;

  Widget _meta(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: _muted),
      const SizedBox(width: 4),
      Flexible(child: Text(tr(text), style: TextStyle(color: _muted, fontSize: 12.5))),
    ],
  );
}
