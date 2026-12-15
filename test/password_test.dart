import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/password_form_screen.dart';
import 'package:first_project/services/password_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppLanguage.locale.value = const Locale('en'));

  test('a new password is checked before it is saved', () {
    expect(newPasswordProblem('secret12', 'secret12'), isNull);
    expect(newPasswordProblem('short', 'short'), 'Password must be at least 8 characters long.');
    expect(newPasswordProblem('secret12', 'secret13'), 'Passwords do not match.');
    expect(newPasswordProblem('secret12', 'secret12', current: ''), 'Enter your current password.');
    expect(newPasswordProblem('secret12', 'secret12', current: 'secret12'), 'Choose a password different from the current one.');
    expect(newPasswordProblem('secret12', 'secret12', current: 'old-pass1'), isNull);
  });

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(find.byKey(ValueKey(key)), text);
    await tester.pump();
  }

  testWidgets('changing the password asks for the current one, then saves', (tester) async {
    String? got;
    var done = 0;
    await tester.pumpWidget(MaterialApp(
      home: PasswordFormScreen(
        title: 'Change password',
        askCurrent: true,
        save: (current, next) async => got = '$current>$next',
        done: (_) => done++,
      ),
    ));
    await type(tester, 'password-current', 'old-pass1');
    await type(tester, 'password-new', 'new-pass1');
    await type(tester, 'password-again', 'new-pass2');
    await tester.tap(find.byKey(const ValueKey('password-save')));
    await tester.pump();
    expect(find.text('Passwords do not match.'), findsOneWidget);
    expect(got, isNull);

    await type(tester, 'password-again', 'new-pass1');
    await tester.tap(find.byKey(const ValueKey('password-save')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 500));
    expect(got, 'old-pass1>new-pass1');
    expect(done, 1);
  });

  testWidgets('says why the password was not changed', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PasswordFormScreen(
        title: 'Change password',
        askCurrent: true,
        save: (_, __) async => throw StateError('The current password is not correct.'),
        done: (_) {},
      ),
    ));
    await type(tester, 'password-current', 'wrong-pass');
    await type(tester, 'password-new', 'new-pass1');
    await type(tester, 'password-again', 'new-pass1');
    await tester.tap(find.byKey(const ValueKey('password-save')));
    await tester.pump();
    await tester.pump();
    expect(find.text('The current password is not correct.'), findsOneWidget);
  });

  testWidgets('a forgotten password needs no current one', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: PasswordFormScreen(title: 'New password', save: (_, __) async {}, done: (_) {}),
    ));
    expect(find.byKey(const ValueKey('password-current')), findsNothing);
    expect(find.byKey(const ValueKey('password-new')), findsOneWidget);
  });

  test('Arabic reads the password texts', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(tr('Change password'), 'تغيير كلمة المرور');
    expect(tr('The current password is not correct.'), 'كلمة المرور الحالية غير صحيحة.');
    AppLanguage.locale.value = const Locale('en');
  });
}
