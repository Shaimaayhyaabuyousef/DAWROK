import 'facility_empty_state.dart';
import 'employee_scanner_screen.dart';
import 'facility_queue_window_picker.dart';
import 'workspace_style.dart';
import '../services/facility_context.dart';
import '../services/booking_cancellation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'facility_add_queue_sheet.dart';
import 'facility_floors_screen.dart';
import 'facility_queue_store.dart';
import 'facility_nav.dart';
import 'action_dialogs.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _primary => ac(Color(0xFF4FAAF3));
Color get _brightBlue => ac(Color(0xFF069FEA));
Color get _dark => fg(Color(0xFF222E43));
Color get _muted => fg(Color(0xFF92A4BE));
Color get _border => bd(Color(0xFFD9EEFC));

/// Facility-side queue management. Navigation index 1 in the facility tab bar.
class FacilityQueuesScreen extends StatefulWidget {
  final ValueChanged<int>? onNavigationTap;
  const FacilityQueuesScreen({super.key, this.onNavigationTap});

  @override
  State<FacilityQueuesScreen> createState() => _FacilityQueuesScreenState();
}

class _FacilityQueuesScreenState extends State<FacilityQueuesScreen> {
  @override
  void initState() {
    super.initState();
    // Refresh the real server list when the screen is opened. The existing
    // AnimatedBuilder will rebuild all cards as soon as it is received.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await FacilityQueueStore.instance.refresh();
        final fid = await FacilityContext.instance.requireFacilityId();
        for (final queue in FacilityQueueStore.instance.queues) {
          await BookingCancellation.resume(fid, 'window_${queue.windowNumber}');
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Unable to load queues: $e'))),
        );
      }
    });
  }

  Future<void> _openAdd(BuildContext context) async {
    if (FacilityQueueStore.instance.work == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          tr('Set your facility’s working hours first from the home screen.'))));
      return;
    }
    final draft = await showFacilityAddQueueSheet(context,
        floors: FacilityQueueStore.instance.floors,
        work: FacilityQueueStore.instance.work);
    if (draft == null || !context.mounted) return;
    if (!await confirmAction(context,
        title: 'Create this queue?',
        message: 'Citizens will be able to book in it right away.',
        icon: Icons.playlist_add_rounded)) {
      return;
    }
    if (!context.mounted) return;
    try { await FacilityQueueStore.instance.create(draft); } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('$e'))));
      return;
    }
    if (!context.mounted) return;
    final warning = FacilityQueueStore.instance.error;
    if (warning == null) {
      await showSuccess(context, 'Queue created successfully');
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Queue saved, but the list did not refresh: $warning'))),
      );
    }
  }

  /// Stops or runs the same queue again: it keeps all its settings, and
  /// each day its numbers start from 1, so it never has to be made again.
  Future<void> _switch(BuildContext context, FacilityQueue queue, bool run) async {
    if (run && queue.adminStop) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('Stopped by DAWROK')),
          content: Text(tr('The DAWROK administration stopped this queue. Contact DAWROK support to run it again.')),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
        ),
      );
      return;
    }
    if (!await confirmAction(context,
        title: run ? 'Run this queue?' : 'Stop this queue?',
        message: run
            ? 'Citizens can book in it again with the same settings. Each day its numbers start from 1.'
            : 'Citizens can no longer book in it. Tickets already booked stay and are served, and all its settings are kept for when you run it again.',
        confirmLabel: run ? 'Run' : 'Stop',
        icon: run ? Icons.play_arrow_rounded : Icons.pause_rounded,
        destructive: !run)) {
      return;
    }
    try {
      await FacilityQueueStore.instance.setActive(queue.windowNumber, run);
      if (context.mounted) await showSuccess(context, run ? 'Queue running' : 'Queue stopped');
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('$e'))));
    }
  }

  Future<void> _edit(BuildContext context, FacilityQueue queue) async {
    final draft = await showFacilityAddQueueSheet(context,
        editing: queue, floors: FacilityQueueStore.instance.floors,
        work: FacilityQueueStore.instance.work);
    if (draft == null || !context.mounted) return;
    if (!await confirmAction(context,
        title: 'Save changes to this queue?',
        icon: Icons.edit_note_rounded)) {
      return;
    }
    if (!context.mounted) return;
    try { await FacilityQueueStore.instance.update(queue.windowNumber, draft); } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('$e'))));
      return;
    }
    if (!context.mounted) return;
    await showSuccess(context, 'Queue updated successfully');
  }

  Future<void> _delete(BuildContext context, FacilityQueue queue) async {
    final confirmed = await confirmAction(context,
        title: 'Delete queue?',
        message: 'Remove Queue #${queue.windowNumber.toString().padLeft(2, '0')}? This cannot be undone.',
        confirmLabel: 'Delete',
        icon: Icons.delete_outline_rounded,
        destructive: true);
    if (!confirmed || !context.mounted) return;
    try { await FacilityQueueStore.instance.delete(queue.windowNumber); } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('$e'))));
      return;
    }
    if (!context.mounted) return;
    await showSuccess(context, 'Queue deleted successfully');
  }

  void _tab(BuildContext context, int index) {
    if (index == 1) return;
    if (widget.onNavigationTap != null) {
      widget.onNavigationTap!(index);
      return;
    }
    if (index == 0) {
      Navigator.pushReplacementNamed(context, 'facility_home_screen');
      return;
    }
    goToFacilityTab(context, index, 1);
  }

  @override
  Widget build(BuildContext context) {
    final store = FacilityQueueStore.instance;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: WorkspaceStyle(child: Scaffold(
        backgroundColor: bg(Colors.white),
        body: SafeArea(
          bottom: false,
          child: AnimatedBuilder(
            animation: store,
            builder: (context, _) => store.queues.isEmpty && store.error == null
                ? FacilityCentered(
                    child: store.hasLoadedQueues
                        ? FacilityEmptyState.queues(action: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _addButton(context),
                          const SizedBox(height: 10),
                          _floorsButton(context, store),
                        ]))
                        : const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
                  )
                : SingleChildScrollView(
              padding: const EdgeInsets.only(top: 47, bottom: 22),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 354),
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final innerWidth = c.maxWidth;
                      return Padding(
                        padding: EdgeInsets.symmetric(horizontal: innerWidth >= 340 ? 25 : 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (store.queues.isNotEmpty) _statistics(store),
                            if (store.error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                tr(store.error!),
                                style: TextStyle(
                                  color: fg(Color(0xFFB42318)), fontSize: 12),
                              ),
                            ],
                            const SizedBox(height: 16),
                            for (final queue in store.queues) ...[
                              _queueCard(context, queue),
                              const SizedBox(height: 10),
                            ],
                            if (store.queues.isNotEmpty) const SizedBox(height: 45),
                            _addButton(context),
                            const SizedBox(height: 10),
                            _floorsButton(context, store),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: FacilityBottomNav(selected: 1, onTap: (index) => _tab(context, index)),
      )),
    );
  }

  Widget _statistics(FacilityQueueStore store) {
    return Container(
      constraints: const BoxConstraints(minHeight: 61),
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        color: bg(Color(0xFFF1FAFF)),
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(13),
        boxShadow: const [BoxShadow(color: Color(0x0D39719A), blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Row(
        children: [
          _stat('TOTAL QUEUES', store.totalQueues.toString().padLeft(2, '0'), _dark),
          Container(height: 39, width: 1, color: _border),
          _stat('IN WAITING', '${store.totalWaiting}', ac(Color(0xFFE48A00))),
          Container(height: 39, width: 1, color: _border),
          _stat('AVG WAIT', '~${store.averageWaitMinutes}m', ac(Color(0xFF00A07B))),
        ],
      ),
    );
  }

  Widget _stat(String label, String value, Color valueColor) {
    return Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(tr(label), textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: _muted)),
          const SizedBox(height: 5),
          Text(tr(value), style: TextStyle(color: valueColor, fontSize: 14, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Future<void> _cancelToday(BuildContext context, FacilityQueue queue) async {
            final yes = await confirmAction(context,
                title: 'Cancel service for today?',
                message: 'Waiting and called tickets will be cancelled. Citizens will be notified and reward points returned.',
                confirmLabel: 'Cancel today’s service',
                cancelLabel: 'Keep service',
                icon: Icons.event_busy_rounded,
                destructive: true);
            if (!yes) return;
            try {
              await BookingCancellation.stopDay('window_${queue.windowNumber}');
              if(context.mounted) await showSuccess(context, 'Service cancelled for today', detail: 'Service cancelled and affected tickets updated.');
            } catch(e) {
              if(context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(tr('Could not finish. Retry to continue: $e'))));
            }
            }

  bool _openingQueue = false;

  Future<void> _manage(BuildContext context, FacilityQueue queue) async {
    if (_openingQueue) return;
    _openingQueue = true;
    try {
      final facilityId = await FacilityContext.instance.requireFacilityId();
      final queueId = queue.documentId ?? 'window_${queue.windowNumber}';
      final window = await resolveOwnerWindow(facilityId, queueId);
      if (!context.mounted) return;
      if (window == null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('No service position is available right now.'))));
        return;
      }
      await Navigator.push(context, MaterialPageRoute(builder: (_) => EmployeeScannerScreen(
        facilityId: facilityId, queueId: queueId,
        windowNumber: window, facilityOwner: true,
      )));
    } catch (error) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Could not open queue: $error'))));
    } finally {
      _openingQueue = false;
    }
  }

  Widget _queueCard(BuildContext context, FacilityQueue queue) {
    final active = queue.isActive;
    return InkWell(
      borderRadius: BorderRadius.circular(17),
      onTap: () => _manage(context, queue),
      child: Container(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 21),
      decoration: BoxDecoration(
        color: bg(Colors.white),
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: _border),
        boxShadow: const [BoxShadow(color: Color(0x09296DA4), blurRadius: 10, offset: Offset(0, 5))],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child:
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: active ? bg(Color(0xFFD5FAE7)) : bg(Color(0xFFFFF4E5)),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(radius: 3, backgroundColor: active ? bg(Color(0xFF0EBC85)) : bg(Color(0xFFFFAE32))),
                            const SizedBox(width: 7),
                            Flexible(child: Text(tr(active ? 'Active' : queue.adminStop ? 'Stopped by DAWROK' : 'Stopped'),
                              style: TextStyle(color: active ? fg(Color(0xFF008A68)) : fg(Color(0xFFFF9917)), fontWeight: FontWeight.w600, fontSize: 11))),
                          ],
                        ),
                      ))),
                        PopupMenuButton<String>(
                          tooltip: tr('Queue options'),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 160),
                          iconSize: 18,
                          onSelected: (_) => _cancelToday(context, queue),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'cancel', child: Text(tr('Cancel today’s service'))),
                          ],
                        ),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        Flexible(child: Text(tr(queue.service), style: TextStyle(color: _dark, fontWeight: FontWeight.w600))),
                        Icon(Icons.chevron_right, size: 18, color: _brightBlue, semanticLabel: tr('Manage queue')),
                      ]),
                      Text(tr('Queue #${queue.windowNumber.toString().padLeft(2, '0')}') +
                          (queue.floor.isEmpty ? '' : ' · ${queue.floor}'),
                        style: TextStyle(color: _muted, fontSize: 12)),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
                Container(
                  constraints: const BoxConstraints(minHeight: 72),
                  width: 109,
                  decoration: BoxDecoration(
                    color: bg(Color(0xFFE5F5FF)),
                    border: Border.all(color: bd(Color(0xFFB6E3FF))),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      WorkspaceIcon('windows', color: fg(Color(0xFF008EDE))),
                      const SizedBox(height: 5),
                      Text(tr(queue.windowCount == 0 ? 'SERVICE' : 'WINDOWS'), style: TextStyle(color: fg(Color(0xFF006FAE)), fontSize: 10, fontWeight: FontWeight.w700)),
                      Text(tr(queue.windowCount == 0 ? 'Direct' : '${queue.windowCount}'), style: TextStyle(color: fg(Color(0xFF006FAE)), fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(color: bd(Color(0xFFEBF0F5)), height: 9),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: QueueWaitSummary(count: queue.beneficiaries, minutes: queue.waitingMinutes),
          ),

          Divider(color: bd(Color(0xFFEBF0F5)), height: 1),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: _actionButton('Delete', Icons.delete_outline_rounded, ac(Color(0xFFE71E49)), ac(Color(0xFFFFF1F2)), () => _delete(context, queue))),
              const SizedBox(width: 6),
              Expanded(child: _actionButton('Edit', Icons.edit_square, ac(Colors.white), ac(Color(0xFF354258)), () => _edit(context, queue))),
              const SizedBox(width: 6),
              Expanded(child: _actionButton(active ? 'Stop queue' : 'Run queue', null, ac(Color(0xFFFF9000)), ac(Color(0xFFFFDEAF)),
                  () => _switch(context, queue, !active))),
            ],
          ),
        ],
      ),
    ));
  }

  Widget _actionButton(String label, IconData? icon, Color color, Color background, VoidCallback pressed) {
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 30),
      child: ElevatedButton(
        onPressed: pressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: background,
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        ),
        child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5, children: [
            if (icon != null) Icon(icon, size: 15),
            Text(tr(label), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
      ),
    );
  }

  Widget _floorsButton(BuildContext context, FacilityQueueStore store) {
    final n = store.floors.length;
    return OutlinedButton.icon(
      key: const ValueKey('open-floors'),
      onPressed: () => Navigator.push(context,
          MaterialPageRoute<void>(builder: (_) => const FacilityFloorsScreen())),
      icon: const Icon(Icons.layers_outlined, size: 20),
      label: Text(tr(n == 0 ? 'Floors' : 'Floors ($n)')),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(46),
        foregroundColor: _brightBlue,
        side: BorderSide(color: _border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    );
  }

  Widget _addButton(BuildContext context) {
    return SizedBox(
      height: 53,
      child: ElevatedButton.icon(
        onPressed: () => _openAdd(context),
        icon: Container(
          height: 26,
          width: 26,
          decoration: BoxDecoration(shape: BoxShape.circle, color: bg(Color(0x556DBEFF))),
          child: const Icon(Icons.add, size: 22),
        ),
        label: Text(tr('Add Queue'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        style: ElevatedButton.styleFrom(
          backgroundColor: _primary,
          foregroundColor: fg(Colors.white),
          elevation: 10,
          shadowColor: const Color(0x4545BAF3),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17)),
        ),
      ),
    );
  }

}

class QueueWaitSummary extends StatelessWidget {
  const QueueWaitSummary({super.key, required this.count, required this.minutes});
  final int count, minutes;
  @override
  Widget build(BuildContext context) => SizedBox(width: double.infinity, child: Wrap(
    alignment: WrapAlignment.spaceBetween, spacing: 6, runSpacing: 4,
    children: [
      Text.rich(TextSpan(children: [
        WidgetSpan(alignment: PlaceholderAlignment.middle, child: WorkspaceIcon('beneficiaries',color:_brightBlue)),
        TextSpan(text:tr('  $count Beneficiaries in queue')),
      ]), style:TextStyle(color:fg(Color(0xFF35445C)),fontSize:11.5)),
      Text(tr('~$minutes min wait'), style:TextStyle(color:fg(Color(0xFF008DE2)),fontSize:11,fontWeight:FontWeight.w600)),
    ],
  ));
}
