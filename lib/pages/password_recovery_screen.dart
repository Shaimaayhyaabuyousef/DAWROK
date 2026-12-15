import 'package:flutter/material.dart';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/theme/app_theme.dart';
import '../services/credit_service.dart';
import '../services/password_service.dart';
import '../services/phone_login.dart';
import '../services/sms_verification.dart';
import 'facility_credit_screen.dart' show SupportButtons;
import 'password_form_screen.dart';
import 'phone_verify_screen.dart';

Color get _primary => ac(const Color(0xFF2196F3));
Color get _ink => fg(const Color(0xFF455771));
Color get _grey => fg(const Color(0xFF8F9299));

/// Forgot password: the mobile number is confirmed by an SMS code. With
/// real SMS the citizen then sets a new password here; until then DAWROK
/// support sets it from the admin dashboard.
class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({super.key});

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _phone = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  void _next() {
    final problem = validateMobile(_phone.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _error = null);
    final phone = localMobile(_phone.text)!;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PhoneVerifyScreen(
        check: SmsCheck.forPhone(phone),
        onVerified: (c) => SmsConfig.mode == SmsMode.firebase
            ? _reset(c, phone)
            : Navigator.of(c).pushReplacement(
                MaterialPageRoute<void>(builder: (_) => RecoveryContactScreen(phone: phone)),
              ),
      ),
    ));
  }

  /// Real SMS: the confirmed number signs in, then the new password is set.
  Future<void> _reset(BuildContext c, String phone) async {
    try {
      await PasswordService.signInWithCode(phone);
    } on StateError catch (e) {
      if (c.mounted) ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(tr(e.message))));
      return;
    }
    if (!c.mounted) return;
    Navigator.of(c).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => PasswordFormScreen(
        title: 'New password',
        save: (_, next) => PasswordService.resetTo(next),
        doneDetail: 'Sign in with your new password.',
        done: (x) => Navigator.of(x).pushNamedAndRemoveUntil('login', (_) => false),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: bg(Colors.white),
        appBar: AppBar(
          backgroundColor: bg(Colors.white),
          foregroundColor: _ink,
          elevation: 0,
          title: Text(tr('Forget Password')),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
                children: [
                  Center(
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(color: _primary.withValues(alpha: .1), shape: BoxShape.circle),
                      child: Icon(Icons.lock_reset_rounded, size: 38, color: _primary),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(tr('Enter the mobile number of your account. We will send you a code to confirm it.'),
                      textAlign: TextAlign.center, style: TextStyle(color: _grey, fontSize: 14.5, height: 1.5)),
                  const SizedBox(height: 24),
                  TextField(
                    key: const ValueKey('recovery-phone'),
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    onSubmitted: (_) => _next(),
                    decoration: InputDecoration(
                      labelText: tr('Mobile phone'),
                      hintText: '059xxxxxxx',
                      prefixIcon: Icon(Icons.phone_iphone_outlined, color: _grey),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(tr(_error!), textAlign: TextAlign.center, style: TextStyle(color: fg(const Color(0xFFC62828)), fontSize: 13)),
                  ],
                  const SizedBox(height: 22),
                  SizedBox(
                    height: 52,
                    child: ElevatedButton(
                      key: const ValueKey('recovery-send'),
                      onPressed: _next,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _primary,
                        foregroundColor: fg(Colors.white),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      child: Text(tr('Send the code'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

Stream<BillingSettings?> _settings() {
  try {
    return CreditService.instance.settings();
  } catch (_) {
    return const Stream.empty();
  }
}

/// After the number is confirmed: DAWROK support sets the new password.
class RecoveryContactScreen extends StatelessWidget {
  const RecoveryContactScreen({super.key, required this.phone, this.settings});
  final String phone;

  /// For tests; read from the administrator's settings otherwise.
  final BillingSettings? settings;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: bg(Colors.white),
        appBar: AppBar(
          backgroundColor: bg(Colors.white),
          foregroundColor: _ink,
          elevation: 0,
          title: Text(tr('Forget Password')),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
                children: [
                  Center(
                    child: Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(color: fg(const Color(0xFF12A875)).withValues(alpha: .12), shape: BoxShape.circle),
                      child: Icon(Icons.verified_rounded, size: 40, color: fg(const Color(0xFF12A875))),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(tr('Your number is confirmed'),
                      textAlign: TextAlign.center, style: TextStyle(color: _ink, fontSize: 21, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(SmsCheck.spaced(phone),
                      textAlign: TextAlign.center, textDirection: TextDirection.ltr,
                      style: TextStyle(color: _grey, fontSize: 15)),
                  const SizedBox(height: 16),
                  Text(tr('Contact DAWROK support from this number, and they will set a new password for your account.'),
                      textAlign: TextAlign.center, style: TextStyle(color: _grey, fontSize: 14.5, height: 1.55)),
                  const SizedBox(height: 22),
                  if (settings != null)
                    SupportButtons(settings: settings!, message: SmsCheck.spaced(phone))
                  else
                    StreamBuilder<BillingSettings?>(
                      stream: _settings(),
                      builder: (context, s) => s.data == null
                          ? const SizedBox.shrink()
                          : SupportButtons(settings: s.data!, message: SmsCheck.spaced(phone)),
                    ),
                  const SizedBox(height: 18),
                  TextButton(
                    onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst || r.settings.name == 'login'),
                    child: Text(tr('Back to sign in')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
