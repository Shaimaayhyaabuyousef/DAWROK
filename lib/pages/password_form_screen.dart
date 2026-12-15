import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/password_service.dart';
import 'action_dialogs.dart';

Color get _primary => ac(const Color(0xFF2196F3));
Color get _ink => fg(const Color(0xFF455771));
Color get _grey => fg(const Color(0xFF8F9299));

/// A new password, typed twice; with the current one when changing it from
/// the settings. [save] does the work and throws a StateError to show.
class PasswordFormScreen extends StatefulWidget {
  const PasswordFormScreen({
    super.key,
    required this.title,
    required this.save,
    required this.done,
    this.askCurrent = false,
    this.doneMessage = 'Password changed',
    this.doneDetail,
  });

  final String title;
  final bool askCurrent;
  final Future<void> Function(String? current, String next) save;

  /// After the success message, with this screen's context.
  final void Function(BuildContext context) done;
  final String doneMessage;
  final String? doneDetail;

  @override
  State<PasswordFormScreen> createState() => _PasswordFormScreenState();
}

class _PasswordFormScreenState extends State<PasswordFormScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _again = TextEditingController();
  bool _hide = true, _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final current = widget.askCurrent ? _current.text : null;
    final problem = newPasswordProblem(_next.text, _again.text, current: current);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(current, _next.text);
      if (!mounted) return;
      setState(() => _busy = false);
      await showSuccess(context, widget.doneMessage, detail: widget.doneDetail);
      if (mounted) widget.done(context);
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'The password was not changed. Try again.');
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: bg(Colors.white),
        appBar: AppBar(
          backgroundColor: bg(Colors.white),
          foregroundColor: _ink,
          elevation: 0,
          title: Text(tr(widget.title)),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 22, 28, 28),
                children: [
                  Center(
                    child: Container(
                      width: 74,
                      height: 74,
                      decoration: BoxDecoration(color: _primary.withValues(alpha: .1), shape: BoxShape.circle),
                      child: Icon(Icons.lock_outline_rounded, size: 34, color: _primary),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(tr('Use 8 characters or more.'), textAlign: TextAlign.center, style: TextStyle(color: _grey, fontSize: 14)),
                  const SizedBox(height: 22),
                  if (widget.askCurrent) ...[
                    _field(_current, 'password-current', 'Current password'),
                    const SizedBox(height: 12),
                  ],
                  _field(_next, 'password-new', 'New password'),
                  const SizedBox(height: 12),
                  _field(_again, 'password-again', 'Confirm the new password'),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(tr(_error!), key: const ValueKey('password-error'), textAlign: TextAlign.center,
                        style: TextStyle(color: fg(const Color(0xFFC62828)), fontSize: 13)),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      key: const ValueKey('password-save'),
                      onPressed: _busy ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primary,
                        foregroundColor: fg(Colors.white),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _busy
                          ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg(Colors.white)))
                          : Text(tr('Save the password'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _field(TextEditingController c, String key, String label) => TextField(
        key: ValueKey(key),
        controller: c,
        obscureText: _hide,
        enabled: !_busy,
        decoration: InputDecoration(
          labelText: tr(label),
          prefixIcon: Icon(Icons.lock_outline, color: _grey, size: 20),
          suffixIcon: IconButton(
            tooltip: tr(_hide ? 'Show password' : 'Hide password'),
            icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: _grey, size: 20),
            onPressed: () => setState(() => _hide = !_hide),
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      );
}
