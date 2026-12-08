import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/organization_service.dart';

Color get _dark => fg(Color(0xFF222E43));
Color get _muted => fg(Color(0xFF7D8DA6));
Color get _border => bd(Color(0xFFD9EEFC));
Color get _blue => ac(Color(0xFF069FEA));
Color get _soft => bg(Color(0xFFF1FAFF));

typedef _Docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>;

/// Home for the owner of an organization with several branches: every branch
/// with its live numbers. The owner watches; branch managers run branches.
class OrganizationHomeScreen extends StatefulWidget {
  const OrganizationHomeScreen({super.key});

  @override
  State<OrganizationHomeScreen> createState() => _OrganizationHomeScreenState();
}

class _OrganizationHomeScreenState extends State<OrganizationHomeScreen> {
  late final Future<String> _orgId = OrganizationService.instance.requireOrgId();
  bool _leaving = false;

  Future<void> _logout() async {
    if (_leaving) return;
    _leaving = true;
    Navigator.of(context).pushNamedAndRemoveUntil('login', (_) => false);
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        backgroundColor: bg(Colors.white),
        foregroundColor: _dark,
        elevation: 0,
        title: Text(tr('Branches')),
        actions: [
          IconButton(
            tooltip: tr('Sign out'),
            icon: const Icon(Icons.logout_rounded),
            onPressed: _logout,
          ),
        ],
      ),
      body: FutureBuilder<String>(
        future: _orgId,
        builder: (context, id) {
          if (id.hasError) return _message('${(id.error is StateError) ? (id.error as StateError).message : id.error}');
          if (!id.hasData) return const Center(child: CircularProgressIndicator());
          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: OrganizationService.instance.organization(id.data!),
            builder: (context, org) {
              if (org.hasError) return _message('Could not load the organization.');
              final data = org.data?.data();
              if (data == null) return const Center(child: CircularProgressIndicator());
              final branches = [
                for (final b in (data['branchIds'] as List? ?? const []))
                  if (b is String && b.isNotEmpty) b,
              ];
              return OrganizationBranchesView(
                name: data['name'] as String? ?? '',
                cards: [for (final fid in branches) _BranchCard(fid: fid)],
              );
            },
          );
        },
      ),
    );
  }

  Widget _message(String text) => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(child: Text(tr(text), textAlign: TextAlign.center,
            style: TextStyle(color: _muted, fontWeight: FontWeight.w600))),
      );
}

/// Streams one branch and its numbers together.
class _BranchStreams extends StatelessWidget {
  final String fid;
  final Widget Function(Map<String, dynamic>? facility, _Docs queues, BranchSummary sum) builder;
  const _BranchStreams({required this.fid, required this.builder});

  @override
  Widget build(BuildContext context) {
    final org = OrganizationService.instance;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: org.branch(fid),
      builder: (context, fac) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: org.queues(fid),
        builder: (context, q) => StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: org.openTickets(fid),
          builder: (context, t) {
            final queues = q.data?.docs ?? const [];
            final sum = BranchSummary.of(
              queues.map((d) => d.data()),
              (t.data?.docs ?? const []).map((d) => d.data()),
            );
            return builder(fac.data?.data(), queues, sum);
          },
        ),
      ),
    );
  }
}

class _BranchCard extends StatelessWidget {
  final String fid;
  const _BranchCard({required this.fid});

  @override
  Widget build(BuildContext context) => _BranchStreams(
        fid: fid,
        builder: (facility, _, sum) => BranchCardView(
          key: ValueKey('branch-$fid'),
          facility: facility,
          sum: sum,
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(
              builder: (_) => OrganizationBranchScreen(fid: fid))),
        ),
      );
}

/// The organization's name and its branch cards.
class OrganizationBranchesView extends StatelessWidget {
  final String name;
  final List<Widget> cards;
  const OrganizationBranchesView({super.key, required this.name, required this.cards});

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Text(name, style: TextStyle(color: _dark, fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(tr('${cards.length} branches'), style: TextStyle(color: _muted, fontSize: 13)),
          const SizedBox(height: 16),
          if (cards.isEmpty)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(child: Text(tr('No branches yet'),
                  style: TextStyle(color: _muted, fontWeight: FontWeight.w600))),
            ),
          for (final c in cards) ...[c, const SizedBox(height: 12)],
        ],
      );
}

/// One branch with its live numbers.
class BranchCardView extends StatelessWidget {
  final Map<String, dynamic>? facility;
  final BranchSummary sum;
  final VoidCallback? onTap;
  const BranchCardView({super.key, required this.facility, required this.sum, this.onTap});

  @override
  Widget build(BuildContext context) {
    final online = facility?['isOnline'] == true && facility?['isActive'] == true;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(color: _border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(branchLabel(facility),
                  style: TextStyle(color: _dark, fontSize: 15.5, fontWeight: FontWeight.w700))),
              _Status(online: online, active: facility?['isActive'] != false),
              Icon(Icons.chevron_right, color: _blue),
            ]),
            if ((facility?['address'] as String? ?? '').isNotEmpty)
              Text(facility!['address'] as String,
                  style: TextStyle(color: _muted, fontSize: 12)),
            const SizedBox(height: 12),
            Row(children: [
              _Stat(value: '${sum.waiting}', label: 'Waiting'),
              _Stat(value: '${sum.called}', label: 'At the window'),
              _Stat(value: '${sum.activeQueues}/${sum.allQueues}', label: 'Open queues'),
            ]),
          ],
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  final bool online;
  final bool active;
  const _Status({required this.online, required this.active});

  @override
  Widget build(BuildContext context) {
    final text = !active ? 'Stopped' : (online ? 'Open' : 'Closed now');
    final color = !active ? fg(Color(0xFFB42318)) : (online ? fg(Color(0xFF008A68)) : fg(Color(0xFFFF9917)));
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 4),
      child: Text(tr(text), style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;
  const _Stat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          margin: const EdgeInsetsDirectional.only(end: 8),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(11)),
          child: Column(children: [
            Text(tr(value), style: TextStyle(color: _dark, fontSize: 17, fontWeight: FontWeight.bold)),
            Text(tr(label), style: TextStyle(color: _muted, fontSize: 11)),
          ]),
        ),
      );
}

/// One branch, read only: its queues, the floor of each, and who is waiting.
class OrganizationBranchScreen extends StatelessWidget {
  final String fid;
  const OrganizationBranchScreen({super.key, required this.fid});

  @override
  Widget build(BuildContext context) {
    return _BranchStreams(
      fid: fid,
      builder: (facility, queues, sum) {
        return BranchQueuesView(
          facility: facility,
          queues: [for (final d in queues) d.data()],
          sum: sum,
        );
      },
    );
  }
}

/// One branch, read only: its queues, the floor of each, and who is waiting.
class BranchQueuesView extends StatelessWidget {
  final Map<String, dynamic>? facility;
  final List<Map<String, dynamic>> queues;
  final BranchSummary sum;
  const BranchQueuesView({super.key, required this.facility, required this.queues, required this.sum});

  @override
  Widget build(BuildContext context) {
    final live = queues.where((q) => q['archived'] != true).toList()
      ..sort((a, b) => ((a['floor'] as String?) ?? '').compareTo((b['floor'] as String?) ?? ''));
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        backgroundColor: bg(Colors.white),
        foregroundColor: _dark,
        elevation: 0,
        title: Text(branchLabel(facility)),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
        children: [
          Row(children: [
            _Stat(value: '${sum.waiting}', label: 'Waiting'),
            _Stat(value: '${sum.called}', label: 'At the window'),
            _Stat(value: '${sum.activeQueues}/${sum.allQueues}', label: 'Open queues'),
          ]),
          const SizedBox(height: 8),
          Text(tr('View only. The branch manager runs this branch.'),
              style: TextStyle(color: _muted, fontSize: 12)),
          const SizedBox(height: 14),
          if (live.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(child: Text(tr('No queues yet'), style: TextStyle(color: _muted))),
            ),
          for (final q in live)
            Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                border: Border.all(color: _border),
                borderRadius: BorderRadius.circular(14),
              ),
              child: ListTile(
                title: Text(tr(q['service'] as String? ?? ''),
                    style: TextStyle(color: _dark, fontWeight: FontWeight.w600)),
                subtitle: Text(
                  [
                    if ((q['floor'] as String? ?? '').isNotEmpty) q['floor'] as String,
                    tr(q['isActive'] == true ? 'Active' : 'Stopped'),
                  ].join(' · '),
                  style: TextStyle(color: _muted, fontSize: 12),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
