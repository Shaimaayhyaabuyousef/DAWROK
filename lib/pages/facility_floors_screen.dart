import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import 'action_dialogs.dart';
import 'facility_queue_store.dart';

Color get _dark => fg(Color(0xFF222E43));
Color get _muted => fg(Color(0xFF92A4BE));
Color get _border => bd(Color(0xFFD9EEFC));
Color get _blue => ac(Color(0xFF069FEA));

/// The branch manager names the floors here; each queue then picks one, and
/// citizens see it on their ticket and when they are called.
class FacilityFloorsScreen extends StatelessWidget {
  const FacilityFloorsScreen({super.key});

  Future<String?> _ask(BuildContext context, String title, [String initial = '']) {
    final field = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr(title)),
        content: TextField(
          key: const ValueKey('floor-name'),
          controller: field,
          autofocus: true,
          maxLength: 40,
          decoration: InputDecoration(hintText: tr('Example: Ground floor')),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, field.text), child: Text(tr('Save'))),
        ],
      ),
    );
  }

  Future<void> _run(BuildContext context, Future<void> Function() work) async {
    try {
      await work();
    } catch (e) {
      if (!context.mounted) return;
      final text = e is StateError ? e.message : '$e';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr(text))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = FacilityQueueStore.instance;
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        final used = <String, int>{};
        for (final q in store.queues) {
          if (q.floor.isNotEmpty) used[q.floor] = (used[q.floor] ?? 0) + 1;
        }
        return FacilityFloorsView(
          floors: store.floors,
          used: used,
          onAdd: () async {
            final name = await _ask(context, 'Add floor');
            if (name == null || !context.mounted) return;
            await _run(context, () => store.addFloor(name));
          },
          onRename: (f) async {
            final name = await _ask(context, 'Rename floor', f);
            if (name == null || !context.mounted) return;
            await _run(context, () => store.renameFloor(f, name));
          },
          onDelete: (f) async {
            if (!await confirmAction(context,
                title: 'Delete floor?',
                confirmLabel: 'Delete',
                destructive: true,
                icon: Icons.layers_clear_outlined)) {
              return;
            }
            if (!context.mounted) return;
            await _run(context, () => store.removeFloor(f));
          },
        );
      },
    );
  }
}

/// The floors list, drawn from plain values.
class FacilityFloorsView extends StatelessWidget {
  final List<String> floors;
  final Map<String, int> used;
  final VoidCallback onAdd;
  final ValueChanged<String> onRename;
  final ValueChanged<String> onDelete;
  const FacilityFloorsView({
    super.key,
    required this.floors,
    required this.used,
    required this.onAdd,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        title: Text(tr('Floors')),
        backgroundColor: bg(Colors.white),
        foregroundColor: _dark,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('add-floor'),
        backgroundColor: _blue,
        foregroundColor: Colors.white,
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: Text(tr('Add floor')),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
        children: [
          Text(
            tr('Add floors if your branch has more than one. Each queue then shows its floor to citizens.'),
            style: TextStyle(color: _muted, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          if (floors.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Center(child: Text(tr('No floors yet'),
                  style: TextStyle(color: _muted, fontWeight: FontWeight.w600))),
            ),
          for (final f in floors)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                border: Border.all(color: _border),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                key: ValueKey('floor-$f'),
                leading: Icon(Icons.layers_outlined, color: _blue),
                title: Text(f, style: TextStyle(color: _dark, fontWeight: FontWeight.w600)),
                subtitle: Text(tr((used[f] ?? 0) == 1 ? '1 queue' : '${used[f] ?? 0} queues'),
                    style: TextStyle(color: _muted, fontSize: 12)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: tr('Rename'),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    onPressed: () => onRename(f),
                  ),
                  IconButton(
                    tooltip: tr('Delete'),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    onPressed: (used[f] ?? 0) > 0
                        ? () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text(tr('Move the queues on this floor first.'))))
                        : () => onDelete(f),
                  ),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
