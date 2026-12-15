import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/sms_verification.dart';

Color get _primary => ac(const Color(0xFF2196F3));
Color get _ink => fg(const Color(0xFF455771));
Color get _grey => fg(const Color(0xFF8F9299));
Color get _red => fg(const Color(0xFFC62828));

/// Confirms the citizen's mobile number with a 6-digit SMS code. In
/// simulated mode the message appears at the top of the screen, as the
/// phone would show it, and is marked as a simulation.
class PhoneVerifyScreen extends StatefulWidget {
  const PhoneVerifyScreen({super.key, required this.check, required this.onVerified});

  final SmsCheck check;

  /// Called once the code is accepted, with this screen's context.
  final void Function(BuildContext context) onVerified;

  @override
  State<PhoneVerifyScreen> createState() => _PhoneVerifyScreenState();
}

class _PhoneVerifyScreenState extends State<PhoneVerifyScreen> {
  final _code = TextEditingController();
  Timer? _tick, _hide;
  bool _busy = false;
  String? _error;
  SmsMessage? _shown;

  SimulatedSmsCheck? get _sim =>
      widget.check is SimulatedSmsCheck ? widget.check as SimulatedSmsCheck : null;

  @override
  void initState() {
    super.initState();
    _sim?.inbox.addListener(_arrived);
    // After the first frame: sending updates this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _send();
    });
  }

  @override
  void dispose() {
    _sim?.inbox.removeListener(_arrived);
    _tick?.cancel();
    _hide?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _arrived() {
    if (!mounted) return;
    setState(() => _shown = _sim!.inbox.value);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  int get _wait {
    final at = widget.check.resendAt;
    if (at == null) return 0;
    final s = (at.difference(DateTime.now()).inMilliseconds / 1000).ceil();
    return s < 0 ? 0 : s;
  }

  void _count() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() {});
      if (_wait == 0) t.cancel();
    });
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.check.send();
      _code.clear();
      _count();
    } on SmsProblem catch (e) {
      _error = e.message;
    } catch (_) {
      _error = 'The code was not sent. Try again later.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _verify() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.check.verify(_code.text);
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onVerified(context);
      return;
    } on SmsProblem catch (e) {
      _error = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  void _fill(SmsMessage m) {
    _code.text = m.code;
    setState(() => _shown = null);
  }

  @override
  Widget build(BuildContext context) {
    final wait = _wait;
    final shown = _shown;
    return Scaffold(
      backgroundColor: bg(Colors.white),
      appBar: AppBar(
        backgroundColor: bg(Colors.white),
        foregroundColor: _ink,
        elevation: 0,
        title: Text(tr('Confirm your number')),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Stack(children: [
          ListView(
            padding: const EdgeInsets.fromLTRB(26, 18, 26, 28),
            children: [
              Center(
                child: Container(
                  width: 78,
                  height: 78,
                  decoration: BoxDecoration(color: _primary.withValues(alpha: .1), shape: BoxShape.circle),
                  child: Icon(Icons.sms_outlined, size: 36, color: _primary),
                ),
              ),
              const SizedBox(height: 18),
              Text(tr('Enter the 6-digit code we sent to'),
                  textAlign: TextAlign.center, style: TextStyle(color: _grey, fontSize: 14.5)),
              const SizedBox(height: 4),
              Text(SmsCheck.spaced(widget.check.phone),
                  key: const ValueKey('sms-phone'),
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(color: _ink, fontSize: 19, fontWeight: FontWeight.w700)),
              const SizedBox(height: 22),
              TextField(
                key: const ValueKey('sms-code'),
                controller: _code,
                enabled: !_busy,
                autofocus: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                maxLength: SmsConfig.codeLength,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => _verify(),
                style: TextStyle(color: _ink, fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: 12),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: '••••••',
                  hintStyle: TextStyle(color: _grey.withValues(alpha: .5), letterSpacing: 12),
                  filled: true,
                  fillColor: bg(const Color(0xFFF5FAFE)),
                  contentPadding: const EdgeInsets.symmetric(vertical: 16),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: bd(const Color(0xFFCFE6FA)))),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: bd(const Color(0xFFCFE6FA)))),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: _primary, width: 1.6)),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(tr(_error!), key: const ValueKey('sms-error'), textAlign: TextAlign.center, style: TextStyle(color: _red, fontSize: 13)),
              ],
              const SizedBox(height: 20),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  key: const ValueKey('sms-verify'),
                  onPressed: _busy ? null : _verify,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _primary,
                    foregroundColor: fg(Colors.white),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  child: _busy
                      ? SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, color: fg(Colors.white)))
                      : Text(tr('Confirm'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                ),
              ),
              const SizedBox(height: 14),
              Center(
                child: wait > 0
                    ? Text(tr('Resend the code in $wait s'), key: const ValueKey('sms-wait'), style: TextStyle(color: _grey, fontSize: 13.5))
                    : TextButton(
                        key: const ValueKey('sms-resend'),
                        onPressed: _busy ? null : _send,
                        child: Text(tr('Send a new code')),
                      ),
              ),
              Center(
                child: TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).maybePop(),
                  child: Text(tr('Change the number'), style: TextStyle(color: _grey)),
                ),
              ),
              if (_sim != null) ...[
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: bg(const Color(0xFFFFF8EC)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.science_outlined, size: 18, color: fg(const Color(0xFFB26A00))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        tr('Demo mode: the message arrives inside the app; no real SMS is sent.'),
                        style: TextStyle(color: fg(const Color(0xFF7A4B00)), fontSize: 12.5, height: 1.45),
                      ),
                    ),
                  ]),
                ),
              ],
            ],
          ),
          // The simulated message, where a phone shows notifications.
          AnimatedPositioned(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOut,
            top: shown == null ? -140 : 8,
            left: 12,
            right: 12,
            child: shown == null ? const SizedBox.shrink() : _SmsBanner(message: shown, onTap: () => _fill(shown)),
          ),
        ]),
      ),
    );
  }
}

class _SmsBanner extends StatelessWidget {
  const _SmsBanner({required this.message, required this.onTap});
  final SmsMessage message;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        key: const ValueKey('sms-banner'),
        color: bg(const Color(0xFFF7F8FA)),
        elevation: 3,
        shadowColor: const Color(0x22000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: bd(const Color(0xFFE3E8EE))),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: fg(const Color(0xFF34C759)), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.chat_bubble, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Text('DAWROK', style: TextStyle(color: _ink, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(color: fg(const Color(0xFFFFE7C2)), borderRadius: BorderRadius.circular(99)),
                      child: Text(tr('Simulated'), style: TextStyle(color: fg(const Color(0xFF7A4B00)), fontSize: 10.5)),
                    ),
                    const Spacer(),
                    Text(tr('now'), style: TextStyle(color: _grey, fontSize: 12)),
                  ]),
                  const SizedBox(height: 3),
                  Text(tr(message.text), style: TextStyle(color: _ink, fontSize: 13.5, height: 1.4)),
                  const SizedBox(height: 4),
                  Text(tr('Tap to fill in the code'), style: TextStyle(color: _primary, fontSize: 12)),
                ]),
              ),
            ]),
          ),
        ),
      );
}
