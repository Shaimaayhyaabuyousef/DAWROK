import 'dart:math';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/phone_verify_screen.dart';
import 'package:first_project/services/sms_verification.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A clock the test moves by hand.
class _Clock {
  DateTime now = DateTime.utc(2026, 12, 15, 10);
  DateTime call() => now;
  void pass(Duration d) => now = now.add(d);
}

Future<String?> _problem(Future<void> f) async {
  try {
    await f;
    return null;
  } on SmsProblem catch (e) {
    return e.message;
  }
}

void main() {
  setUp(() => AppLanguage.locale.value = const Locale('en'));

  test('simulated SMS: a 6-digit code that arrives in the app', () async {
    final clock = _Clock();
    final check = SimulatedSmsCheck('+970 599 123 456', random: Random(3), clock: clock.call);
    expect(check.phone, '0599123456');
    expect(await _problem(check.verify('123456')), 'Ask for a code first.');
    await check.send();
    final msg = check.inbox.value!;
    expect(msg.code, matches(RegExp(r'^[0-9]{6}$')));
    expect(msg.text, contains(msg.code));
    expect(msg.to, '0599123456');
    expect(await _problem(check.verify('12ab')), 'Enter the 6-digit code.');
    final wrong = msg.code == '000000' ? '111111' : '000000';
    expect(await _problem(check.verify(wrong)), 'The code is not correct.');
    expect(await _problem(check.verify(' ${msg.code} ')), isNull);
    expect(check.verified, isTrue);
  });

  test('simulated SMS: limited tries, expiry and resend', () async {
    final clock = _Clock();
    final check = SimulatedSmsCheck('0599123456', random: Random(5), clock: clock.call);
    await check.send();
    final first = check.inbox.value!.code;
    final wrong = first == '000000' ? '111111' : '000000';
    for (var i = 0; i < SmsConfig.maxTries; i++) {
      expect(await _problem(check.verify(wrong)), 'The code is not correct.');
    }
    expect(await _problem(check.verify(first)), 'Too many wrong tries. Ask for a new code.');
    // A new code only after a minute.
    expect(await _problem(check.send()), 'Wait a moment before asking for a new code.');
    clock.pass(const Duration(seconds: 61));
    await check.send();
    final second = check.inbox.value!.code;
    clock.pass(const Duration(seconds: 59));
    expect(await _problem(check.verify(second == '000000' ? '111111' : '000000')), 'The code is not correct.');
    clock.pass(const Duration(seconds: 2));
    expect(await _problem(check.verify(second)), 'The code has expired. Ask for a new one.');
    clock.pass(const Duration(seconds: 1));
    await check.send();
    expect(await _problem(check.verify(check.inbox.value!.code)), isNull);
  });

  test('numbers for SMS and for reading', () {
    expect(SmsCheck.international('0599123456'), '+970599123456');
    expect(SmsCheck.spaced('0599123456'), '059 912 3456');
    expect(SmsCheck.forPhone('0599123456'), isA<SimulatedSmsCheck>());
    expect(PhoneProof.take('0599123456'), isNull);
  });

  testWidgets('the code screen shows the message and goes on once it is right', (tester) async {
    final check = SimulatedSmsCheck('0599123456', random: Random(7));
    var verified = 0;
    await tester.pumpWidget(MaterialApp(
      home: PhoneVerifyScreen(check: check, onVerified: (_) => verified++),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('059 912 3456'), findsOneWidget);
    expect(find.byKey(const ValueKey('sms-banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('sms-wait')), findsOneWidget);

    final code = check.inbox.value!.code;
    await tester.enterText(find.byKey(const ValueKey('sms-code')), code == '000000' ? '111111' : '000000');
    await tester.tap(find.byKey(const ValueKey('sms-verify')));
    await tester.pump();
    expect(find.text('The code is not correct.'), findsOneWidget);
    expect(verified, 0);

    // Tapping the message fills in the code.
    await tester.tap(find.byKey(const ValueKey('sms-banner')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text(code), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sms-verify')));
    await tester.pump();
    expect(verified, 1);
  });

  test('Arabic reads the SMS texts', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(tr('Confirm your number'), 'تأكيد رقم الجوال');
    expect(tr('Resend the code in 42 s'), 'إعادة الإرسال بعد 42 ث');
    expect(tr('DAWROK: your verification code is 482913. It expires in 1 minute. Do not share it.'),
        'دَوْرُك: رمز التحقق 482913. صالح لمدة دقيقة واحدة. لا تشاركه مع أحد.');
    AppLanguage.locale.value = const Locale('en');
  });
}
