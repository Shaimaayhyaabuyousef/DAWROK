import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/branch_service.dart';
import '../services/organization_service.dart';
import 'action_dialogs.dart';
import 'facility_add_branch_screen.dart';
import 'facility_nav.dart';
import 'organization_home_screen.dart';

/// The main branch's list of its organization's branches, live.
class FacilityBranchesPanel extends StatefulWidget {
  final MainBranch org;
  const FacilityBranchesPanel({super.key, required this.org});

  @override
  State<FacilityBranchesPanel> createState() => _FacilityBranchesPanelState();
}

class _FacilityBranchesPanelState extends State<FacilityBranchesPanel> {
  late final Stream<MainBranch?> _org = BranchService.instance.watch(widget.org);

  @override
  Widget build(BuildContext context) => StreamBuilder<MainBranch?>(
        stream: _org,
        initialData: widget.org,
        builder: (context, snap) {
          final m = snap.data;
          if (snap.hasError || m == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(tr('Could not load the branches.'),
                    textAlign: TextAlign.center, style: TextStyle(color: facilityMuted)),
              ),
            );
          }
          return BranchesPanelView(
            name: m.name,
            count: m.branchIds.length,
            limit: m.limit,
            onAdd: m.full
                ? null
                : () => Navigator.push(context, MaterialPageRoute<void>(
                    builder: (_) => FacilityAddBranchScreen(org: m))),
            cards: [
              for (final fid in [
                m.mainFacilityId,
                ...m.branchIds.where((b) => b != m.mainFacilityId),
              ])
                _LiveBranchCard(org: m, fid: fid),
            ],
          );
        },
      );
}

/// The organization's branches: how many of the plan's places are used, a
/// card per branch, and the button that adds one.
class BranchesPanelView extends StatelessWidget {
  final String name;
  final int count;
  final int limit;
  final List<Widget> cards;
  final VoidCallback? onAdd;
  const BranchesPanelView({
    super.key,
    required this.name,
    required this.count,
    required this.limit,
    required this.cards,
    this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    final used = limit <= 0 ? 1.0 : (count / limit).clamp(0.0, 1.0);
    return ListView(
      padding: const EdgeInsetsDirectional.fromSTEB(19, 6, 19, 24),
      children: [
        Text(name, style: TextStyle(color: facilityDark, fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Container(
          key: const ValueKey('branch-limit'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: bg(Color(0xFFF1FAFF)),
            border: Border.all(color: facilityBorder),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.account_tree_outlined, size: 18, color: facilityBlue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('Branches: $count of $limit'),
                    style: TextStyle(color: facilityDark, fontWeight: FontWeight.w700, fontSize: 14)),
              ),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: used,
                minHeight: 7,
                backgroundColor: bd(Color(0xFFDCE9F4)),
                color: facilityBlue,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr(onAdd == null
                  ? 'Your plan has no more branches. Ask the administrator to raise it.'
                  : 'The main branch counts as one. Each branch has its own manager account.'),
              style: TextStyle(color: facilityMuted, fontSize: 11.5),
            ),
          ]),
        ),
        const SizedBox(height: 16),
        for (final c in cards) ...[c, const SizedBox(height: 12)],
        const SizedBox(height: 4),
        SizedBox(
          height: 54,
          child: ElevatedButton.icon(
            key: const ValueKey('add-branch'),
            onPressed: onAdd,
            style: ElevatedButton.styleFrom(
              backgroundColor: facilityBlue,
              foregroundColor: fg(Colors.white),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            icon: const Icon(Icons.add_business_outlined, size: 22),
            label: Text(tr('Add Branch'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          ),
        ),
      ],
    );
  }
}

/// One branch card with what the main branch may do to it.
class BranchManageCard extends StatelessWidget {
  final Widget card;
  final bool isMain;
  final bool active;
  final VoidCallback? onSwitch;
  const BranchManageCard({
    super.key,
    required this.card,
    required this.isMain,
    required this.active,
    this.onSwitch,
  });

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card,
          const SizedBox(height: 6),
          if (isMain)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: bg(Color(0xFFE8F5FF)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(tr('Main branch · this account'),
                    style: TextStyle(color: fg(Color(0xFF007AB6)), fontSize: 11.5, fontWeight: FontWeight.w600)),
              ),
            )
          else
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SizedBox(
                height: 34,
                child: OutlinedButton.icon(
                  onPressed: onSwitch,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: active ? fg(Color(0xFFC86B00)) : fg(Color(0xFF008A60)),
                    backgroundColor: active ? bg(Color(0xFFFFFBEB)) : bg(Color(0xFFECFFF4)),
                    side: BorderSide(color: active ? bd(Color(0xFFF7D86E)) : bd(Color(0xFF9EF4C8))),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                  ),
                  icon: Icon(active ? Icons.pause_circle_outline : Icons.play_circle_outline, size: 17),
                  label: Text(tr(active ? 'Stop branch' : 'Resume branch')),
                ),
              ),
            ),
        ],
      );
}

class _LiveBranchCard extends StatelessWidget {
  final MainBranch org;
  final String fid;
  const _LiveBranchCard({required this.org, required this.fid});

  @override
  Widget build(BuildContext context) => BranchStreams(
        fid: fid,
        builder: (facility, _, sum) {
          final isMain = fid == org.mainFacilityId;
          final active = facility?['isActive'] != false;
          return BranchManageCard(
            key: ValueKey('manage-$fid'),
            isMain: isMain,
            active: active,
            card: BranchCardView(
              key: ValueKey('branch-$fid'),
              facility: facility,
              sum: sum,
              onTap: isMain
                  ? null
                  : () => Navigator.push(context, MaterialPageRoute<void>(
                      builder: (_) => OrganizationBranchScreen(fid: fid))),
            ),
            onSwitch: isMain || facility == null
                ? null
                : () => _switch(context, branchLabel(facility), !active),
          );
        },
      );

  Future<void> _switch(BuildContext context, String label, bool on) async {
    if (!await confirmAction(
      context,
      title: on ? 'Resume this branch?' : 'Stop this branch?',
      message: on
          ? 'Citizens can find and book it again once its manager opens it.'
          : 'It disappears from search and its manager cannot sign in until you resume it.',
      confirmLabel: on ? 'Resume' : 'Stop',
      destructive: !on,
      icon: on ? Icons.play_circle_outline : Icons.pause_circle_outline,
    )) {
      return;
    }
    try {
      await BranchService.instance.setBranchActive(org, fid, on);
      if (context.mounted) await showSuccess(context, on ? 'Branch resumed' : 'Branch stopped', detail: label);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr(e is StateError ? e.message : '$e'))));
      }
    }
  }
}
