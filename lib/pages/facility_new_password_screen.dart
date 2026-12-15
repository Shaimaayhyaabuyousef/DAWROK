import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/branch_service.dart';
import 'facility_nav.dart';

/// A branch manager's first sign-in: the main branch chose the first
/// password, so the manager replaces it before opening the branch.
class FacilityNewPasswordScreen extends StatefulWidget {
  /// Replaces the password; the live account unless a test gives its own.
  final Future<void> Function(String current, String next)? replace;
  const FacilityNewPasswordScreen({super.key, this.replace});

  @override
  State<FacilityNewPasswordScreen> createState() => _FacilityNewPasswordScreenState();
}

class _FacilityNewPasswordScreenState extends State<FacilityNewPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_working || !_form.currentState!.validate()) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      final replace = widget.replace ?? BranchService.instance.replaceFirstPassword;
      await replace(_current.text, _next.text);
      if (!mounted) return;
      Navigator.of(context).pushNamedAndRemoveUntil('facility_home_screen', (_) => false);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e is StateError
          ? e.message
          : e is FirebaseAuthException && e.code == 'network-request-failed'
              ? 'Cannot reach the server right now. Check the connection and try again.'
              : 'The password was not changed. Try again.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _signOut() async {
    Navigator.of(context).pushNamedAndRemoveUntil('login', (_) => false);
    await FirebaseAuth.instance.signOut();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: bg(Colors.white),
        appBar: AppBar(
          backgroundColor: bg(Colors.white),
          foregroundColor: facilityDark,
          elevation: 0,
          automaticallyImplyLeading: false,
          title: Text(tr('Choose your password')),
          actions: [
            IconButton(
              tooltip: tr('Sign out'),
              icon: const Icon(Icons.logout_rounded),
              onPressed: _working ? null : _signOut,
            ),
          ],
        ),
        body: SafeArea(
          child: Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
              children: [
                Icon(Icons.lock_reset_rounded, size: 46, color: facilityBlue),
                const SizedBox(height: 10),
                Text(tr('Your branch account was created with a first password. Choose your own password to continue.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg(Color(0xFF485971)), fontSize: 13.5, height: 1.55)),
                const SizedBox(height: 22),
                _field(_current, 'first-password', 'First password',
                    check: (v) => v.isEmpty ? tr('Required') : null),
                const SizedBox(height: 12),
                _field(_next, 'new-password', 'New password',
                    check: (v) => v.length < branchPasswordMin
                        ? tr('The password needs 8 characters or more.')
                        : v == _current.text
                            ? tr('Choose a password different from the first one.')
                            : null),
                const SizedBox(height: 12),
                _field(_again, 'new-password-again', 'Repeat the new password',
                    check: (v) => v != _next.text ? tr('The passwords do not match.') : null),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Text(tr(_error!), style: TextStyle(color: fg(Color(0xFFC62828)), fontSize: 12.5)),
                ],
                const SizedBox(height: 22),
                SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    key: const ValueKey('save-password'),
                    onPressed: _working ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: facilityBlue,
                      foregroundColor: fg(Colors.white),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text(tr(_working ? 'Saving...' : 'Save and continue'),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _field(TextEditingController c, String key, String label,
          {required String? Function(String v) check}) =>
      TextFormField(
        key: ValueKey(key),
        controller: c,
        obscureText: true,
        enabled: !_working,
        validator: (v) => check(v ?? ''),
        style: TextStyle(fontSize: 14, color: facilityDark),
        decoration: InputDecoration(
          labelText: tr(label),
          isDense: true,
          prefixIcon: Icon(Icons.lock_outline, color: facilityMuted, size: 20),
          contentPadding: const EdgeInsets.symmetric(vertical: 13, horizontal: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBlue)),
        ),
      );
}
