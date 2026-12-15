import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/organization_service.dart';
import 'center_details_screen.dart';

Color get _dark => fg(Color(0xFF192337));
Color get _muted => fg(Color(0xFF7D8DA6));
Color get _blue => ac(Color(0xFF069FEA));

/// One of the organization's other branches, as a citizen sees it.
typedef OtherBranch = ({String label, bool open, int? waiting, VoidCallback onTap});

/// The organization's other open branches with how many wait in each, so a
/// citizen can choose a less crowded one.
class OtherBranches extends StatefulWidget {
  final String orgId;
  final String orgName;
  final String currentId;
  final String reward;
  const OtherBranches({
    super.key,
    required this.orgId,
    required this.orgName,
    required this.currentId,
    this.reward = 'none',
  });

  @override
  State<OtherBranches> createState() => _OtherBranchesState();
}

class _OtherBranchesState extends State<OtherBranches> {
  // Kept across rebuilds: the facility page redraws every minute.
  late Stream<QuerySnapshot<Map<String, dynamic>>> _branches = _query();
  final _queues = <String, Stream<QuerySnapshot<Map<String, dynamic>>>>{};

  Stream<QuerySnapshot<Map<String, dynamic>>> _query() => FirebaseFirestore.instance
      .collection('facilities')
      .where('orgId', isEqualTo: widget.orgId)
      .where('isActive', isEqualTo: true)
      .snapshots();

  @override
  void didUpdateWidget(OtherBranches old) {
    super.didUpdateWidget(old);
    if (old.orgId != widget.orgId) {
      _branches = _query();
      _queues.clear();
    }
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _queuesOf(DocumentReference<Map<String, dynamic>> ref) =>
      _queues.putIfAbsent(
          ref.id,
          () => ref
              .collection('queues')
              .where('isActive', isEqualTo: true)
              .where('archived', isEqualTo: false)
              .snapshots());

  @override
  Widget build(BuildContext context) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _branches,
        builder: (context, snap) {
          final others = (snap.data?.docs ?? const <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              .where((d) => d.id != widget.currentId)
              .toList()
            ..sort((a, b) => branchLabel(a.data()).compareTo(branchLabel(b.data())));
          if (snap.hasError || others.isEmpty) return const SizedBox.shrink();
          return _Waiting(
            branches: others,
            queuesOf: _queuesOf,
            builder: (waiting) => OtherBranchesView(
              orgName: widget.orgName,
              branches: [
                for (final d in others)
                  (
                    label: branchLabel(d.data()),
                    open: d.data()['isOnline'] == true,
                    waiting: waiting[d.id],
                    onTap: () => Navigator.push(context, MaterialPageRoute<void>(
                        builder: (_) => CenterDetailsScreen(
                              reward: widget.reward,
                              name: d.data()['name'] as String? ?? '',
                              facilityId: d.id,
                              address: d.data()['address'] as String? ?? '',
                              rating: '',
                              openingFrom: '',
                              openingTo: '',
                            ))),
                  ),
              ],
            ),
          );
        },
      );
}

/// Adds up the people waiting in each open branch's queues.
class _Waiting extends StatelessWidget {
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> branches;
  final Stream<QuerySnapshot<Map<String, dynamic>>> Function(DocumentReference<Map<String, dynamic>>) queuesOf;
  final Widget Function(Map<String, int> waiting) builder;
  const _Waiting({required this.branches, required this.queuesOf, required this.builder});

  @override
  Widget build(BuildContext context) => _step(0, const {});

  Widget _step(int i, Map<String, int> found) {
    if (i >= branches.length) return builder(found);
    final b = branches[i];
    // A closed branch's queues are not shown to citizens.
    if (b.data()['isOnline'] != true) return _step(i + 1, found);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: queuesOf(b.reference),
      builder: (context, q) {
        final docs = q.data?.docs;
        final next = docs == null
            ? found
            : {
                ...found,
                b.id: docs.fold<int>(0, (n, d) => n + ((d.data()['waitingCount'] as num?)?.toInt() ?? 0)),
              };
        return _step(i + 1, next);
      },
    );
  }
}

class OtherBranchesView extends StatelessWidget {
  final String orgName;
  final List<OtherBranch> branches;
  const OtherBranchesView({super.key, required this.orgName, required this.branches});

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('other-branches'),
        margin: const EdgeInsets.only(top: 18),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        decoration: BoxDecoration(
          color: bg(Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: bd(Color(0xFFE5ECF4))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Icon(Icons.account_tree_outlined, size: 18, color: _blue),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  orgName.isEmpty ? tr('Other branches') : tr('Other branches of $orgName'),
                  style: TextStyle(color: _dark, fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 3, bottom: 6),
              child: Text(tr('Choose a less crowded branch if it suits you.'),
                  style: TextStyle(color: _muted, fontSize: 11.5)),
            ),
            for (final b in branches)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: b.onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(children: [
                    Expanded(
                      child: Text(b.label,
                          style: TextStyle(color: _dark, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                    Text(
                      tr(!b.open
                          ? 'Closed now'
                          : b.waiting == null
                              ? 'Open'
                              : b.waiting == 0
                                  ? 'No one waiting'
                                  : '${b.waiting} waiting'),
                      style: TextStyle(
                        color: !b.open ? fg(Color(0xFFFF9917)) : fg(Color(0xFF008A68)),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Icon(Icons.chevron_right, color: _blue, size: 20),
                  ]),
                ),
              ),
          ],
        ),
      );
}
