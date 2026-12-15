import 'facility_empty_state.dart';
import 'package:flutter/material.dart';
import 'action_dialogs.dart';
import 'package:flutter/services.dart';
import 'facility_nav.dart';
import 'facility_staff_store.dart';
import 'facility_add_staff_screen.dart';
import 'facility_staff_code_dialog.dart';
import 'facility_branches_panel.dart';
import '../services/branch_service.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
class FacilityStaffScreen extends StatefulWidget {
  const FacilityStaffScreen({super.key});

  @override
  State<FacilityStaffScreen> createState() => _FacilityStaffScreenState();
}

class _FacilityStaffScreenState extends State<FacilityStaffScreen> {
  /// 0: staff, 1: branches (a main branch only).
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await BranchService.instance.load();
      } catch (e) {
        debugPrint('DAWROK main branch check: $e');
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        await FacilityStaffStore.instance.refresh();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Could not load staff from Firebase: $e'))),
          );
        }
      }
    });
  }

  @override Widget build(BuildContext context) => ValueListenableBuilder<MainBranch?>(
    valueListenable: BranchService.instance.current,
    builder: (context, _, __) {
      final org = BranchService.instance.isMain ? BranchService.instance.current.value : null;
      if (org == null) return _staffPage(context, top: 45);
      return Scaffold(
        backgroundColor: bg(Colors.white),
        body: SafeArea(bottom: false, child: Column(children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(19, 18, 19, 10),
            child: ManagementTabs(selected: _tab, onSelect: (i) => setState(() => _tab = i)),
          ),
          Expanded(child: _tab == 0 ? _staffBody(context, top: 6) : FacilityBranchesPanel(org: org)),
        ])),
        bottomNavigationBar: const FacilityBottomNav(selected: 2),
      );
    },
  );

  Widget _staffPage(BuildContext context, {required double top}) => Scaffold(
    backgroundColor: bg(Colors.white),
    body: SafeArea(bottom: false, child: _staffBody(context, top: top)),
    bottomNavigationBar: const FacilityBottomNav(selected: 2),
  );

  Widget _staffBody(BuildContext context, {required double top}) => AnimatedBuilder(
      animation: FacilityStaffStore.instance,
      builder: (context, _) {
        final store = FacilityStaffStore.instance;
        if (store.staff.isEmpty && store.error == null) {
          return FacilityCentered(
            child: store.hasLoadedStaff
                ? FacilityEmptyState.staff(action: _addButton(context))
                : const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          );
        }
        return Column(children: [
        Expanded(child: ListView(padding: EdgeInsetsDirectional.fromSTEB(19, top, 19, 20), children: [
          if (FacilityStaffStore.instance.error != null) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: SelectableText(tr(FacilityStaffStore.instance.error!),
                style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
            ),
          ],
          ...FacilityStaffStore.instance.staff.map((s) => Padding(padding: const EdgeInsets.only(bottom: 16), child: _staffCard(context, s))),
          const SizedBox(height: 3),
          _addButton(context),
        ])),
      ]);
      },
    );

  Widget _addButton(BuildContext context) => SizedBox(height: 54, child: ElevatedButton.icon(
    onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const FacilityAddStaffScreen())),
    style: ElevatedButton.styleFrom(backgroundColor: facilityBlue, foregroundColor: fg(Colors.white), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
    icon: const Icon(Icons.add_circle_outline, size: 24), label: Text(tr('Add Staff Member'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600))));

  Future<void> _write(BuildContext context, Future<void> Function() action, {
    String? ask, String? askDetail, String confirmLabel = 'Confirm',
    bool destructive = false, IconData icon = Icons.help_outline_rounded, String? done,
  }) async {
    if (ask != null && !await confirmAction(context, title: ask, message: askDetail,
        confirmLabel: confirmLabel, destructive: destructive, icon: icon)) {
      return;
    }
    try {
      await action();
      if (done != null && context.mounted) await showSuccess(context, done);
    }
    catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(e.toString()))));
    }
  }
  Future<void> _reissue(BuildContext context, FacilityStaff staff) async {
    try {
      final issued = await FacilityStaffStore.instance.replaceInvite(staff);
      if (!context.mounted) return;
      await showStaffCodeDialog(
        context,
        code: issued.code,
        facilityNumber: issued.facilityNumber,
        staffName: staff.name,
        expiresAt: issued.expiresAt,
      );
    } catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('$e'))),
      );
    }
  }

  Widget _inviteCard(BuildContext context, FacilityStaff staff) {
    final code = staff.linkCode;
    if (code == null || code.isEmpty) return const SizedBox.shrink();
    final expired = staff.codeExpiresAt != null &&
        DateTime.now().isAfter(staff.codeExpiresAt!);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: bg(Color(0xFFF0F9FF)),
        border: Border.all(color: bd(Color(0xFFBDE6FF))),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.key_outlined, color: fg(Color(0xFF008DD8)), size: 18),
          const SizedBox(width: 7),
          Expanded(child: Text(tr('Employee Link Code'),
              style: TextStyle(color: facilityDark,
                fontWeight: FontWeight.w600, fontSize: 13))),
          Text(tr(expired ? 'Expired' : 'Valid for 24h'),
            style: TextStyle(fontSize: 11,
              color: expired ? Colors.redAccent : fg(Color(0xFF007CB2)))),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: SelectableText(tr(code),
            style: TextStyle(color: facilityDark,
              fontWeight: FontWeight.bold, fontSize: 15))),
          IconButton(
            tooltip: tr('Copy employee link code'),
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(tr('Code copied to clipboard'))),
                );
              }
            },
            icon: Icon(Icons.copy_outlined,
              color: fg(Color(0xFF008DD8)), size: 21),
          ),
        ]),
        if (expired)
          Text(tr('Generate a new code before the employee joins.'),
            style: TextStyle(color: Colors.redAccent, fontSize: 11)),
      ]),
    );
  }

  Widget _staffCard(BuildContext context, FacilityStaff s) {
    final isPending = s.state == StaffState.pending;
    final active = s.state == StaffState.active;
    return Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: bg(Colors.white),
      border: Border.all(color: bd(Color(0xFFE0E9F1))), borderRadius: BorderRadius.circular(20),
      boxShadow: const [BoxShadow(color: Color(0x0C2A5C86), blurRadius: 9, offset: Offset(0, 5))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(s.name), style: TextStyle(color: facilityDark, fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 5),
            if (!isPending) Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, children: [
              Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3), decoration: BoxDecoration(color: active ? bg(Color(0xFFECFFF4)) : bg(Color(0xFFFFF3E6)), border: Border.all(color: active ? bd(Color(0xFF9EF4C8)) : bd(Color(0xFFFFD9A2))), borderRadius: BorderRadius.circular(5)), child: Text(tr(active ? 'Active' : 'Stopped'), style: TextStyle(color: active ? fg(Color(0xFF008A60)) : fg(Color(0xFFD57A00)), fontSize: 12))),
              Text(tr(s.window), style: TextStyle(color: fg(Color(0xFF60738E)), fontSize: 13)),
            ]),
          ])),
          Container(height: 65, width: 65, decoration: BoxDecoration(color: bg(Color(0xFFE2F4FF)), border: Border.all(color: bd(Color(0xFFA7E3FF)), width: 2), borderRadius: BorderRadius.circular(12)), child: Center(child: Text(tr(_initials(s.name)), style: TextStyle(fontSize: 21, color: fg(Color(0xFF008FD3)))))),
        ]),
        const SizedBox(height: 10),
        Text(tr(s.description.isNotEmpty ? s.description : _roleDescription(s.role)), style: TextStyle(color: fg(Color(0xFF485971)), height: 1.55, fontSize: 13)),
        Divider(height: 25, color: bd(Color(0xFFE5EBF1))),
        if (isPending) ...[
          if (s.linkCode != null) _inviteCard(context, s),
          if (s.hasJoinRequest) ...[
            if (s.requesterPhone != null) Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr('Request from: ${s.requesterPhone}'),
                style: TextStyle(fontSize: 12, color: facilityMuted))),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              _action('Reject', Icons.cancel_outlined,
                ac(Color(0xFFEB2856)), ac(Color(0xFFFFF1F3)),
                () => _write(context, () => FacilityStaffStore.instance.reject(s),
                  ask: 'Reject this join request?', confirmLabel: 'Reject', destructive: true,
                  icon: Icons.person_off_outlined, done: 'Request rejected')),
              const SizedBox(width: 8),
              _action('Accept', Icons.check_circle_outline,
                ac(Color(0xFF6FAE34)), ac(Color(0xFFE8F4D9)),
                () => _write(context, () => FacilityStaffStore.instance.approve(s),
                  ask: 'Accept this employee?', askDetail: s.name, confirmLabel: 'Accept',
                  icon: Icons.how_to_reg_outlined, done: 'Employee accepted successfully')),
            ]),
          ] else ...[
            Text(tr('Waiting for the employee to enter their invitation code.'),
              style: TextStyle(fontSize: 12, color: facilityMuted)),
            const SizedBox(height: 9),
            Align(alignment: AlignmentDirectional.centerEnd,
              child: _action(s.linkCode == null ? 'New Code' : 'Regenerate Code', Icons.key_outlined,
                ac(Color(0xFF007AB6)), ac(Color(0xFFE8F5FF)),
                () => _reissue(context, s))),
          ],
        ]
        else ...[
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            _action('Delete', Icons.delete_outline, ac(Color(0xFFEB2856)), ac(Color(0xFFFFF1F3)), () async {
              await _write(context, () => FacilityStaffStore.instance.remove(s),
                ask: 'Delete ${s.name}?', askDetail: 'This cannot be undone.', confirmLabel: 'Delete',
                destructive: true, icon: Icons.delete_outline_rounded, done: 'Employee deleted successfully');
            }), const SizedBox(width: 8),
            _action('Edit', Icons.edit_note_outlined, ac(Color(0xFF34455E)), ac(Color(0xFFF2F5F9)), () => Navigator.push(context, MaterialPageRoute(builder: (_) => FacilityAddStaffScreen(editing: s)))),
          ]),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, height: 38, child: OutlinedButton.icon(
            onPressed: () => s.joinStatus == 'approved'
              ? _write(context, () => FacilityStaffStore.instance.changeState(s, active ? StaffState.suspended : StaffState.active),
                  ask: active ? 'Suspend this employee?' : 'Restore this employee?',
                  askDetail: s.name, destructive: active,
                  icon: active ? Icons.block : Icons.check_circle_outline,
                  done: active ? 'Employee suspended' : 'Employee restored')
              : _reissue(context, s),
            style: OutlinedButton.styleFrom(foregroundColor: fg(Color(0xFFC86B00)), backgroundColor: bg(Color(0xFFFFFBEB)), side: BorderSide(color: bd(Color(0xFFF7D86E))), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
            icon: Icon(active ? Icons.block : Icons.check_circle_outline, size: 16), label: Text(tr(s.joinStatus == 'approved'
              ? (active ? 'Removal of validity' : 'Restore validity')
              : 'Generate New Code')),
          )),
        ],
      ]),
    );
  }
  Widget _action(String label, IconData icon, Color inkC, Color pageC, VoidCallback callback) =>
    SizedBox(height: 35, child: OutlinedButton.icon(onPressed: callback, style: OutlinedButton.styleFrom(backgroundColor: pageC, foregroundColor: inkC, side: BorderSide(color: inkC.withValues(alpha: .2)), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)), padding: const EdgeInsets.symmetric(horizontal: 10)), icon: Icon(icon, size: 17), label: Text(tr(label))));
  String _initials(String name) => name.split(' ').where((s) => s.isNotEmpty).take(2).map((s) => s[0]).join().toUpperCase();
  String _roleDescription(StaffRole role) => switch (role) {
    StaffRole.windowOfficer => 'Window Officer: Handles queue intake and customer check-ins.',
    StaffRole.supervisor => 'Queue Supervisor: Oversees staff and queue operations.',
    StaffRole.logistics => 'Logistics: Coordinates deliveries and service operations.',
  };
}

/// The two parts of a main branch's Management tab.
class ManagementTabs extends StatelessWidget {
  final int selected;
  final ValueChanged<int> onSelect;
  const ManagementTabs({super.key, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: bg(Color(0xFFF1F6FB)),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(children: [
      _tab(0, 'Staff', Icons.badge_outlined),
      _tab(1, 'Branches', Icons.account_tree_outlined),
    ]),
  );

  Widget _tab(int i, String label, IconData icon) {
    final on = i == selected;
    return Expanded(child: Semantics(
      selected: on,
      button: true,
      child: InkWell(
        key: ValueKey('management-tab-$i'),
        borderRadius: BorderRadius.circular(11),
        onTap: () => onSelect(i),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 42,
          decoration: BoxDecoration(
            color: on ? bg(Colors.white) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: on ? const [BoxShadow(color: Color(0x142A5C86), blurRadius: 6, offset: Offset(0, 2))] : null,
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: on ? facilityBlue : facilityMuted),
            const SizedBox(width: 6),
            Text(tr(label), style: TextStyle(
              color: on ? facilityDark : facilityMuted,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500, fontSize: 14)),
          ]),
        ),
      ),
    ));
  }
}
