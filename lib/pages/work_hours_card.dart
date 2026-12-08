import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/work_hours.dart';

/// The facility's working hours on its home screen. Arrival times for every
/// queue are given inside them.
class WorkHoursCard extends StatelessWidget {
  final WorkHours? work;
  final bool loaded;
  final VoidCallback? onEdit;
  const WorkHoursCard({super.key, required this.work, this.loaded = true, this.onEdit});

  @override
  Widget build(BuildContext context) {
    final missing = work == null && loaded;
    return Container(
      key: const ValueKey('work-hours-card'),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: missing ? bg(Color(0xFFFFF8EC)) : bg(Colors.white),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: missing ? bd(Color(0xFFFFD79A)) : bd(Color(0xFFD9EEFC))),
      ),
      child: Row(children: [
        Icon(Icons.access_time_rounded, color: ac(Color(0xFF069FEA)), size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Working hours'), style: TextStyle(fontSize: 12, color: fg(Color(0xFF7D8DA6)))),
            const SizedBox(height: 2),
            Text(
              work == null ? tr(loaded ? 'Not set yet' : '—') : tr(work!.label),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: fg(Color(0xFF222E43))),
            ),
          ]),
        ),
        TextButton(
          key: const ValueKey('edit-work-hours'),
          onPressed: onEdit,
          child: Text(tr(work == null ? 'Set' : 'Edit')),
        ),
      ]),
    );
  }
}
