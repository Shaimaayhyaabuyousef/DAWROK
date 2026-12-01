import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/employee_access_service.dart';
import 'package:first_project/l10n/app_language.dart';

import 'package:first_project/theme/app_theme.dart';
Color get _primary => ac(Color(0xFF2196F3));

/// Waiting is persisted in Firestore; this page is just a live viewer.
/// Closing the app never cancels the request or approval.
class EmployeePendingScreen extends StatefulWidget {
  const EmployeePendingScreen({super.key});
  @override
  State<EmployeePendingScreen> createState() => _EmployeePendingScreenState();
}
class _EmployeePendingScreenState extends State<EmployeePendingScreen> {
  bool _routing = false;
  Future<void> _continueAfterApproval() async {
    if (_routing) return;
    _routing = true;
    try {
      final next = await EmployeeAccessService.instance.currentDestination();
      if (!mounted) return;
      if (next == 'employee_home_screen' ||
          next == 'employee_profile_screen') {
        Navigator.pushNamedAndRemoveUntil(context, next, (_) => false);
      }
    } finally {
      _routing = false;
    }
  }
  bool _leaving = false;

  /// Leave for the main sign-in screen first, then sign out. Signing out
  /// first rebuilt this page with no user, which started a second
  /// navigation at the same moment and left a black screen.
  Future<void> _logout() async {
    if (_leaving) return;
    _leaving = true;
    final navigator = Navigator.of(context);
    navigator.pushNamedAndRemoveUntil('login', (_) => false);
    await FirebaseAuth.instance.signOut();
  }
  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (!_leaving) {
        _leaving = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pushNamedAndRemoveUntil(
            context, 'login', (_) => false);
        });
      }
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return StreamBuilder<DocumentSnapshot<Map<String,dynamic>>>(
      stream: FirebaseFirestore.instance.collection('staff_memberships')
          .doc(user.uid).snapshots(),
      builder: (context, membership) {
        if (membership.data?.data()?['state'] == 'active') {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _continueAfterApproval();
          });
        }
        return StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(
          stream: FirebaseFirestore.instance.collection('staff_join_requests')
            .where('employeeUid', isEqualTo: user.uid).limit(1).snapshots(),
          builder: (context, joins) {
            final claims = joins.data?.docs ?? [];
            final status = claims.isEmpty
              ? 'not_requested'
              : (claims.first.data()['status'] as String? ?? 'requested');
            final rejected = status == 'rejected';
            final approved = status == 'approved' ||
                membership.data?.data()?['state'] == 'active';
            return Scaffold(
              backgroundColor: bg(Colors.white),
              body: SafeArea(child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 27),
                child: Column(children: [
                  Align(alignment: AlignmentDirectional.centerStart,
                    child: IconButton(
                      onPressed: _logout,
                      icon: Icon(Icons.logout, color: fg(Color(0xFF8EA1B9))))),
                  const Spacer(),
                  CircleAvatar(
                    radius: 64,
                    backgroundColor: bg(Color(0xFFE8F7FF)),
                    child: Icon(rejected
                      ? Icons.cancel_outlined
                      : approved ? Icons.verified_user_outlined
                          : Icons.hourglass_top_rounded,
                      size: 66, color: rejected ? Colors.redAccent : _primary)),
                  const SizedBox(height: 27),
                  Text(tr(rejected
                    ? 'Request Rejected'
                    : approved ? 'Approval Received'
                    : 'Waiting for Approval'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 27, fontWeight: FontWeight.w700,
                      color: fg(Color(0xFF24334B)))),
                  const SizedBox(height: 14),
                  Text(tr(rejected
                      ? 'Your facility did not approve the request. Ask the facility for a new invitation code.'
                      : approved
                        ? 'Your facility has approved you. Your employee profile will open now.'
                        : 'Your request was sent to the facility. Once the facility accepts, your account will become available.'),
                    style: TextStyle(
                      height: 1.6, fontSize: 14,
                      color: fg(Color(0xFF8594AC))),
                    textAlign: TextAlign.center),
                  const SizedBox(height: 23),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(17),
                    decoration: BoxDecoration(
                      color: bg(Color(0xFFF1F9FF)),
                      border: Border.all(color: bd(Color(0xFFD5EBFC))),
                      borderRadius: BorderRadius.circular(16)),
                    child: Column(children: [
                      Text(tr('ACCOUNT STATUS'),
                        style: TextStyle(color: fg(Color(0xFF92A7C1)),
                          fontSize: 11, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(tr(rejected ? 'Rejected' :
                        approved ? 'Approved' : 'Pending facility review'),
                        style: TextStyle(
                          color: rejected ? Colors.redAccent : _primary,
                          fontWeight: FontWeight.w700)),
                      const SizedBox(height: 9),
                      if (claims.isNotEmpty) Text(tr(claims.first.data()['phone'] as String? ?? ''),
                        style: TextStyle(fontSize: 12,
                          color: fg(Color(0xFF7487A3)))),
                    ]),
                  ),
                  if (membership.hasError || joins.hasError) ...[
                    const SizedBox(height: 10),
                    Text(tr('Unable to check status: ${membership.error ?? joins.error}'),
                      style: const TextStyle(color: Colors.red)),
                  ],
                  const SizedBox(height: 25),
                  Text(tr('You can close the application. Approval will remain saved and be checked at your next sign-in.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: fg(Color(0xFF8CA2B8)), fontSize: 12)),
                  const Spacer(),
                  SizedBox(
                    height: 53, width: double.infinity,
                    child: ElevatedButton(
                      onPressed: rejected ? _logout : _continueAfterApproval,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primary,
                        foregroundColor: fg(Colors.white),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13))),
                      child: Text(tr(rejected ? 'Return to Staff Login'
                        : 'Check My Status')))),
                  const SizedBox(height: 35),
                ]),
              )),
            );
          },
        );
      },
    );
  }
}
