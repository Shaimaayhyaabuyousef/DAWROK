import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/branch_service.dart';
import '../services/phone_login.dart';
import 'action_dialogs.dart';
import 'facility_nav.dart';
import 'workspace_style.dart';

/// The main branch adds a branch: its name, address, and its manager's
/// login phone and first password, as the administrator does for a facility.
class FacilityAddBranchScreen extends StatefulWidget {
  final MainBranch org;

  /// Saves the branch; the live service unless a test gives its own.
  final Future<BranchAdded> Function(BranchDraft draft)? save;

  const FacilityAddBranchScreen({super.key, required this.org, this.save});

  @override
  State<FacilityAddBranchScreen> createState() => _FacilityAddBranchScreenState();
}

class _FacilityAddBranchScreenState extends State<FacilityAddBranchScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _hide = true;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  BranchDraft get _draft => BranchDraft(
        branchName: _name.text,
        address: _address.text,
        phone: _phone.text,
        password: _password.text,
      );

  Future<void> _submit() async {
    if (_working) return;
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final problem = branchDraftProblem(_draft, orgName: widget.org.name);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    if (!await confirmAction(
      context,
      title: 'Add this branch?',
      message: branchFacilityName(widget.org.name, _name.text),
      confirmLabel: 'Add',
      icon: Icons.add_business_outlined,
    )) {
      return;
    }
    if (!mounted) return;
    setState(() => _working = true);
    final draft = _draft;
    try {
      final save = widget.save ?? ((d) => BranchService.instance.addBranch(widget.org, d));
      final added = await save(draft);
      if (!mounted) return;
      setState(() => _working = false);
      await _done(draft, added);
      if (mounted) Navigator.of(context).pop(added);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String _message(Object e) {
    if (e is StateError) return e.message;
    if (e is FirebaseException) {
      return switch (e.code) {
        'network-request-failed' || 'unavailable' => 'Cannot reach the server right now. Check the connection and try again.',
        'permission-denied' => 'The branch was not added. Check that your organization is active and has room for another branch.',
        'too-many-requests' => 'Too many attempts. Wait a little and try again.',
        _ => 'The branch was not added: ${e.message ?? e.code}',
      };
    }
    return '$e';
  }

  /// The login to hand to the branch manager, once.
  Future<void> _done(BranchDraft d, BranchAdded added) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          backgroundColor: bg(Colors.white),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: Text(tr('Branch added'), style: TextStyle(color: facilityDark, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(branchFacilityName(widget.org.name, d.branchName),
                  style: TextStyle(color: facilityDark, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Text(tr('Give the branch manager this mobile number and password. They will choose a new password when they first sign in.'),
                  style: TextStyle(color: fg(Color(0xFF485971)), fontSize: 13, height: 1.5)),
              const SizedBox(height: 12),
              _line('Mobile number', localMobile(d.phone) ?? d.phone),
              _line('Facility number', added.facilityId),
              if (!added.linked) ...[
                const SizedBox(height: 10),
                Text(tr('The manager’s first sign-in will finish setting up the account.'),
                    style: TextStyle(color: fg(Color(0xFFC86B00)), fontSize: 12)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Done'))),
          ],
        ),
      );

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(tr(label), style: TextStyle(color: facilityMuted, fontSize: 12.5))),
          SelectableText(value, style: TextStyle(color: facilityDark, fontWeight: FontWeight.w700)),
          IconButton(
            tooltip: tr('Copy'),
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.copy_outlined, size: 17, color: facilityBlue),
            onPressed: () => Clipboard.setData(ClipboardData(text: value)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => WorkspaceStyle(
        child: Scaffold(
          backgroundColor: bg(Colors.white),
          appBar: AppBar(
            backgroundColor: bg(Colors.white),
            foregroundColor: facilityDark,
            elevation: 0,
            title: Text(tr('Add Branch')),
          ),
          body: SafeArea(
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
                children: [
                  _label('Branch name'),
                  _field(_name, 'branch-name', 'For example: Rimal',
                      icon: Icons.storefront_outlined, max: branchNameMax,
                      check: (v) => v.trim().isEmpty ? 'Required' : null),
                  if (_name.text.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(start: 4, bottom: 4),
                      child: Text(
                        tr('Citizens will see: ${branchFacilityName(widget.org.name, _name.text)}'),
                        style: TextStyle(color: facilityMuted, fontSize: 12),
                      ),
                    ),
                  const SizedBox(height: 10),
                  _label('Branch address'),
                  _field(_address, 'branch-address', 'Street and area',
                      icon: Icons.place_outlined, max: 200),
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: bg(Color(0xFFF7FBFF)),
                      border: Border.all(color: facilityBorder),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Branch manager account'),
                          style: TextStyle(color: facilityDark, fontSize: 15, fontWeight: FontWeight.bold)),
                      Text(tr('The manager signs in with this number and password, then chooses a new password.'),
                          style: TextStyle(color: facilityMuted, fontSize: 11.5)),
                      const SizedBox(height: 12),
                      _label('Manager mobile number'),
                      _field(_phone, 'branch-phone', '059xxxxxxx',
                          icon: Icons.phone_iphone_outlined,
                          keyboard: TextInputType.phone,
                          check: (v) => validateMobile(v) == null ? null : tr(validateMobile(v)!)),
                      const SizedBox(height: 10),
                      _label('First password'),
                      _field(_password, 'branch-password', '8 characters or more',
                          icon: Icons.lock_outline, obscure: _hide,
                          suffix: IconButton(
                            tooltip: tr(_hide ? 'Show password' : 'Hide password'),
                            icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                color: facilityMuted, size: 20),
                            onPressed: () => setState(() => _hide = !_hide),
                          ),
                          check: (v) => v.length < branchPasswordMin
                              ? tr('The password needs 8 characters or more.')
                              : null),
                    ]),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 14),
                    Text(tr(_error!), key: const ValueKey('branch-error'),
                        style: TextStyle(color: fg(Color(0xFFC62828)), fontSize: 12.5)),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton.icon(
                      key: const ValueKey('save-branch'),
                      onPressed: _working ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: facilityBlue,
                        foregroundColor: fg(Colors.white),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: _working
                          ? SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: fg(Colors.white)))
                          : const Icon(Icons.add_business_outlined),
                      label: Text(tr(_working ? 'Adding…' : 'Add Branch'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(tr(text), style: TextStyle(color: facilityDark, fontSize: 13.5, fontWeight: FontWeight.w600)),
      );

  Widget _field(TextEditingController c, String key, String hint, {
    required IconData icon,
    int? max,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboard,
    String? Function(String v)? check,
  }) =>
      TextFormField(
        key: ValueKey(key),
        controller: c,
        obscureText: obscure,
        keyboardType: keyboard,
        maxLength: max,
        enabled: !_working,
        validator: check == null ? null : (v) => check(v ?? ''),
        style: TextStyle(fontSize: 14, color: facilityDark),
        decoration: InputDecoration(
          hintText: tr(hint),
          counterText: '',
          isDense: true,
          prefixIcon: Icon(icon, color: facilityMuted, size: 20),
          suffixIcon: suffix,
          filled: true,
          fillColor: bg(Colors.white),
          contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBorder)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: facilityBlue)),
        ),
      );
}
