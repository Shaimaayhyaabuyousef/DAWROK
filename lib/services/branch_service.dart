import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'app_check_setup.dart';
import 'facility_context.dart';
import 'phone_login.dart';

/// The organization whose main branch the signed-in manager runs.
class MainBranch {
  final String uid;
  final String orgId;
  final String mainFacilityId;
  final String name;
  final List<String> branchIds;
  final int limit;

  const MainBranch({
    required this.uid,
    required this.orgId,
    required this.mainFacilityId,
    required this.name,
    required this.branchIds,
    required this.limit,
  });

  bool get full => branchIds.length >= limit;

  /// [org] as the main branch [fid] run by [uid] sees it; null when [uid]
  /// does not run that organization's main branch.
  static MainBranch? of(String uid, String fid, String oid, Map<String, dynamic>? org) {
    if (org == null || org['isActive'] != true || org['ownerUid'] != uid ||
        org['mainFacilityId'] != fid) {
      return null;
    }
    return MainBranch(
      uid: uid,
      orgId: oid,
      mainFacilityId: fid,
      name: (org['name'] as String? ?? '').trim(),
      branchIds: [
        for (final b in (org['branchIds'] as List? ?? const []))
          if (b is String && b.isNotEmpty) b,
      ],
      limit: (org['branchLimit'] as num?)?.toInt() ?? 1,
    );
  }
}

/// What the main branch writes to add a branch.
class BranchDraft {
  final String branchName;
  final String address;
  final String phone;
  final String password;

  const BranchDraft({
    required this.branchName,
    required this.address,
    required this.phone,
    required this.password,
  });
}

/// A branch just added: its number, and whether its login is linked yet.
class BranchAdded {
  final String facilityId;
  final bool linked;
  const BranchAdded(this.facilityId, {this.linked = true});
}

/// The longest branch name and the shortest first password.
const branchNameMax = 60;
const branchPasswordMin = 8;

/// The name citizens see: the organization's name, then the branch's.
String branchFacilityName(String org, String branch) => '${org.trim()} · ${branch.trim()}';

/// Why [d] cannot be saved, or null when it can.
String? branchDraftProblem(BranchDraft d, {String orgName = ''}) {
  final name = d.branchName.trim();
  if (name.isEmpty) return 'Enter the branch name.';
  if (name.length > branchNameMax) return 'The branch name is too long.';
  if (branchFacilityName(orgName, name).length > 120) return 'The branch name is too long.';
  if (d.address.trim().length > 200) return 'The address is too long.';
  if (localMobile(d.phone) == null) return 'Enter a valid 059 or 056 mobile number.';
  if (d.password.length < branchPasswordMin) return 'The password needs 8 characters or more.';
  return null;
}

/// A six-digit facility number, the same form the administrator gives.
String newFacilityNumber(Random r) => '${100000 + r.nextInt(900000)}';

/// The main branch adds and manages the organization's other branches.
///
/// A branch is added in three steps, each allowed by the security rules only
/// in this order: its login is created, the branch is reserved for that
/// login, and the login links itself to the branch. If the last step is cut
/// off, the branch manager's first sign-in finishes it ([linkReservedBranch]).
class BranchService {
  BranchService._();
  static final instance = BranchService._();

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// The signed-in manager's organization, when they run its main branch.
  final current = ValueNotifier<MainBranch?>(null);

  /// Whether the signed-in manager runs a main branch, as last loaded.
  bool get isMain {
    final m = current.value;
    return m != null && m.uid == FirebaseAuth.instance.currentUser?.uid;
  }

  Future<MainBranch?> load() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return current.value = null;
    try {
      final facility = await FacilityContext.instance.requireFacility();
      final oid = facility.data()?['orgId'];
      if (oid is! String || oid.isEmpty) return current.value = null;
      final org = await _db.collection('organizations').doc(oid).get();
      return current.value = MainBranch.of(uid, facility.id, oid, org.data());
    } on FirebaseException catch (e) {
      // A branch that is not the main one may not read its organization.
      if (e.code == 'permission-denied') return current.value = null;
      rethrow;
    }
  }

  Stream<MainBranch?> watch(MainBranch m) => _db
      .collection('organizations')
      .doc(m.orgId)
      .snapshots()
      .map((s) => current.value = MainBranch.of(m.uid, m.mainFacilityId, m.orgId, s.data()));

  /// Adds a branch and its manager's login.
  Future<BranchAdded> addBranch(MainBranch org, BranchDraft d) async {
    final problem = branchDraftProblem(d, orgName: org.name);
    if (problem != null) throw StateError(problem);
    final fresh = MainBranch.of(org.uid, org.mainFacilityId, org.orgId,
        (await _db.collection('organizations').doc(org.orgId).get()).data());
    if (fresh == null) throw StateError('Only the main branch can add branches.');
    if (fresh.full) throw StateError('You have reached the number of branches in your plan.');

    final phone = localMobile(d.phone)!;
    final app = await Firebase.initializeApp(
      name: 'dawrok-branch-${DateTime.now().microsecondsSinceEpoch}',
      options: Firebase.app().options,
    );
    final auth = FirebaseAuth.instanceFor(app: app);
    final store = FirebaseFirestore.instanceFor(app: app);
    var created = false;
    String? fid;
    try {
      await AppCheckSetup.activateFor(app);
      final user = await _login(auth, store, phone, d.password, onCreated: () => created = true);
      // An earlier attempt may have reserved the branch already.
      final reserved = await _reservedFor(store, user.uid) ??
          await _reserve(fresh, d, phone, user.uid);
      fid = reserved;
      try {
        await linkReservedBranch(store, user, reserved);
      } catch (e) {
        // The branch is reserved; its manager's first sign-in links it.
        debugPrint('DAWROK branch link deferred: $e');
        return BranchAdded(reserved, linked: false);
      }
      return BranchAdded(reserved);
    } catch (_) {
      // Nothing reserved for a login made just now: remove the login again,
      // so the number can be used once the problem is fixed.
      if (created && fid == null) {
        try {
          await auth.currentUser?.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      try {
        await auth.signOut();
      } catch (_) {}
      try {
        await app.delete();
      } catch (_) {}
    }
  }

  /// A new login for [phone], or the one an interrupted attempt left with no
  /// profile and the same password.
  Future<User> _login(FirebaseAuth auth, FirebaseFirestore store, String phone,
      String password, {required VoidCallback onCreated}) async {
    final email = mobileLoginId(phone);
    try {
      final c = await auth.createUserWithEmailAndPassword(email: email, password: password);
      onCreated();
      return c.user!;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'weak-password') {
        throw StateError('The password needs 8 characters or more.');
      }
      if (e.code != 'email-already-in-use') rethrow;
    }
    User user;
    try {
      user = (await auth.signInWithEmailAndPassword(email: email, password: password)).user!;
    } on FirebaseAuthException {
      throw StateError('This mobile number already has an account.');
    }
    final profile = await store.collection('users').doc(user.uid).get();
    if (profile.exists) throw StateError('This mobile number already has an account.');
    return user;
  }

  Future<String?> _reservedFor(FirebaseFirestore store, String uid) async {
    final q = await store
        .collection('facilities')
        .where('ownerUid', isEqualTo: uid)
        .where('isActive', isEqualTo: true)
        .limit(1)
        .get();
    if (q.docs.isEmpty) return null;
    final f = q.docs.first;
    return (f.data()['orgId'] as String? ?? '').isEmpty ? null : f.id;
  }

  /// Reserves a new branch for [ownerUid] and adds it to the organization.
  Future<String> _reserve(MainBranch org, BranchDraft d, String phone, String ownerUid) async {
    final orgRef = _db.collection('organizations').doc(org.orgId);
    final branch = d.branchName.trim();
    final r = Random.secure();
    for (var attempt = 0; ; attempt++) {
      final fid = newFacilityNumber(r);
      try {
        await _db.runTransaction((tx) async {
          final o = await tx.get(orgRef);
          final now = MainBranch.of(org.uid, org.mainFacilityId, org.orgId, o.data());
          if (now == null) throw StateError('Only the main branch can add branches.');
          if (now.full) throw StateError('You have reached the number of branches in your plan.');
          tx.set(_db.collection('facilities').doc(fid), {
            'facilityNumber': fid,
            'ownerUid': ownerUid,
            'name': branchFacilityName(now.name, branch),
            'categoryId': o.data()!['categoryId'],
            'phone': phone,
            'address': d.address.trim(),
            'isActive': true,
            'isOnline': false,
            'nextWindowNumber': 0,
            'orgId': org.orgId,
            'orgName': now.name,
            'branchName': branch,
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.update(orgRef, {'branchIds': [...now.branchIds, fid]});
        });
        return fid;
      } on FirebaseException catch (e) {
        // A taken number reads as refused; try another a few times.
        if (e.code != 'permission-denied' || attempt >= 2) rethrow;
      }
    }
  }

  /// Links [user] to the branch reserved for it: its profile as the branch's
  /// manager, who replaces the first password on signing in.
  static Future<void> linkReservedBranch(
      FirebaseFirestore store, User user, String fid) async {
    final f = (await store.collection('facilities').doc(fid).get()).data();
    if (f == null || f['ownerUid'] != user.uid) {
      throw StateError('The branch could not be linked to its account.');
    }
    await store.collection('users').doc(user.uid).set({
      'uid': user.uid,
      'role': 'facility',
      'status': 'active',
      'facilityId': fid,
      'displayName': f['name'],
      'email': user.email,
      'phone': f['phone'],
      'mustChangePassword': true,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// On sign-in with no profile: the branch reserved for this login, linked
  /// now. False when there is none (an employee, for example).
  static Future<bool> linkOnSignIn(FirebaseFirestore store, User user) async {
    final q = await store
        .collection('facilities')
        .where('ownerUid', isEqualTo: user.uid)
        .where('isActive', isEqualTo: true)
        .limit(1)
        .get();
    if (q.docs.isEmpty) return false;
    final f = q.docs.first;
    if ((f.data()['orgId'] as String? ?? '').isEmpty) return false;
    await linkReservedBranch(store, user, f.id);
    return true;
  }

  /// Whether citizens still hold tickets at [fid].
  Future<bool> hasOpenTickets(String fid) async {
    final q = await _db
        .collection('bookings')
        .where('facilityId', isEqualTo: fid)
        .where('status', whereIn: ['waiting', 'called'])
        .limit(1)
        .get();
    return q.docs.isNotEmpty;
  }

  /// Stops or resumes a branch. Stopping is refused while citizens still
  /// hold tickets there, as in the administrator's dashboard.
  Future<void> setBranchActive(MainBranch org, String fid, bool on) async {
    if (fid == org.mainFacilityId) throw StateError('The main branch cannot be stopped here.');
    if (!on && await hasOpenTickets(fid)) {
      throw StateError('Citizens still hold tickets in this branch. Ask its manager to cancel today’s service first, then try again.');
    }
    await _db.collection('facilities').doc(fid).update(
        on ? {'isActive': true} : {'isActive': false, 'isOnline': false});
  }

  /// The branch manager replaces the first password.
  Future<void> replaceFirstPassword(String current, String next) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) throw StateError('Please sign in again.');
    if (next.length < branchPasswordMin) throw StateError('The password needs 8 characters or more.');
    if (next == current) throw StateError('Choose a password different from the first one.');
    try {
      await user.reauthenticateWithCredential(
          EmailAuthProvider.credential(email: user.email!, password: current));
    } on FirebaseAuthException {
      throw StateError('The current password is not correct.');
    }
    await user.updatePassword(next);
    await _db.collection('users').doc(user.uid).update({'mustChangePassword': false});
  }
}
