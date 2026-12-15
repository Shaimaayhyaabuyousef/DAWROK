import 'package:first_project/services/phone_login.dart';
import 'package:first_project/pages/password_recovery_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('forgot password confirms the number by SMS, then points to support', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PasswordRecoveryScreen()),
              ),
              child: const Text('Signin'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Signin'));
    await settle();
    await tester.tap(find.byKey(const ValueKey('recovery-send')));
    await settle();
    expect(find.text('Enter a valid 059 or 056 mobile number.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('recovery-phone')), '0591234567');
    await tester.tap(find.byKey(const ValueKey('recovery-send')));
    await settle();
    expect(find.text('059 123 4567'), findsOneWidget);
    final message = tester.widget<Text>(find.textContaining('verification code is')).data!;
    expect(RegExp(r'[0-9]{6}').hasMatch(message), isTrue);
    await tester.tap(find.byKey(const ValueKey('sms-banner')));
    await settle();
    await tester.tap(find.byKey(const ValueKey('sms-verify')));
    await settle();
    expect(find.text('Your number is confirmed'), findsOneWidget);
    await tester.tap(find.text('Back to sign in'));
    await settle();
    expect(find.text('Signin'), findsOneWidget);
  });
  test('the same Palestinian mobile has one sign-in identity', () {
    for (final value in [
      '0591234567',
      '591234567',
      '+970 59-123-4567',
      '٠٠٩٧٠٥٩١٢٣٤٥٦٧',
      '۰۵۹۱۲۳۴۵۶۷',
    ]) {
      expect(localMobile(value), '0591234567');
      expect(mobileLoginId(value), 'p970591234567@login.dawrok.invalid');
    }
    expect(localMobile('0561234567'), '0561234567');
    for (final invalid in [
      '',
      'someone@example.com',
      '0591234567x',
      '1234',
      '+1 555 123 4567',
    ]) {
      expect(localMobile(invalid), isNull);
    }
  });
}
