import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// What the organization owner sees for one branch.
class BranchSummary {
  final int activeQueues;
  final int allQueues;
  final int waiting;
  final int called;
  final List<String> floors;

  const BranchSummary({
    this.activeQueues = 0,
    this.allQueues = 0,
    this.waiting = 0,
    this.called = 0,
    this.floors = const [],
  });

  /// Counts from the branch's queue documents and its open tickets.
  static BranchSummary of(
    Iterable<Map<String, dynamic>> queues,
    Iterable<Map<String, dynamic>> tickets,
  ) {
    final live = queues.where((q) => q['archived'] != true).toList();
    final floors = <String>[];
    for (final q in live) {
      final f = (q['floor'] as String? ?? '').trim();
      if (f.isNotEmpty && !floors.contains(f)) floors.add(f);
    }
    return BranchSummary(
      allQueues: live.length,
      activeQueues: live.where((q) => q['isActive'] == true).length,
      waiting: tickets.where((t) => t['status'] == 'waiting').length,
      called: tickets.where((t) => t['status'] == 'called').length,
      floors: floors,
    );
  }
}

/// The branch's display name: its own branch name, else the facility name.
String branchLabel(Map<String, dynamic>? facility) {
  final branch = (facility?['branchName'] as String? ?? '').trim();
  if (branch.isNotEmpty) return branch;
  return (facility?['name'] as String? ?? '').trim();
}

/// Reads for the organization owner. The owner only reads: each branch
/// manager runs their own branch.
class OrganizationService {
  OrganizationService._();
  static final instance = OrganizationService._();
  final _db = FirebaseFirestore.instance;

  Future<String> requireOrgId() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) throw StateError('Please sign in again.');
    final me = (await _db.collection('users').doc(uid).get()).data();
    final oid = me?['orgId'];
    if (me?['role'] != 'organization' || me?['status'] != 'active' ||
        oid is! String || oid.isEmpty) {
      throw StateError('This account is not linked to an organization.');
    }
    return oid;
  }

  Stream<DocumentSnapshot<Map<String, dynamic>>> organization(String oid) =>
      _db.collection('organizations').doc(oid).snapshots();

  Stream<DocumentSnapshot<Map<String, dynamic>>> branch(String fid) =>
      _db.collection('facilities').doc(fid).snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> queues(String fid) =>
      _db.collection('facilities').doc(fid).collection('queues').snapshots();

  Stream<QuerySnapshot<Map<String, dynamic>>> openTickets(String fid) => _db
      .collection('bookings')
      .where('facilityId', isEqualTo: fid)
      .where('status', whereIn: ['waiting', 'called'])
      .snapshots();
}
