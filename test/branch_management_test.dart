import 'dart:math';

import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/facility_add_branch_screen.dart';
import 'package:first_project/pages/facility_branches_panel.dart';
import 'package:first_project/pages/facility_new_password_screen.dart';
import 'package:first_project/pages/facility_staff_screen.dart';
import 'package:first_project/pages/other_branches.dart';
import 'package:first_project/services/branch_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _org = MainBranch(
  uid: 'main-owner',
  orgId: 'org-a',
  mainFacilityId: '200001',
  name: 'Bank',
  branchIds: ['200001', '200002'],
  limit: 3,
);

BranchDraft _draft({String name = 'Rimal', String address = '', String phone = '0599000002', String password = 'secret12'}) =>
    BranchDraft(branchName: name, address: address, phone: phone, password: password);

Widget _app(Widget home, {Map<String, WidgetBuilder> routes = const {}}) =>
    MaterialApp(home: home, routes: routes);

void main() {
  setUp(() => AppLanguage.locale.value = const Locale('en'));

  group('main branch', () {
    final org = {
      'name': 'Bank',
      'isActive': true,
      'ownerUid': 'main-owner',
      'mainFacilityId': '200001',
      'branchIds': ['200001', '200002', 7, ''],
      'branchLimit': 3,
    };

    test('is the organization only for its main branch manager', () {
      final m = MainBranch.of('main-owner', '200001', 'org-a', org)!;
      expect(m.branchIds, ['200001', '200002']);
      expect(m.limit, 3);
      expect(m.full, isFalse);
      expect(MainBranch.of('someone-else', '200001', 'org-a', org), isNull);
      expect(MainBranch.of('main-owner', '200002', 'org-a', org), isNull);
      expect(MainBranch.of('main-owner', '200001', 'org-a', {...org, 'isActive': false}), isNull);
      expect(MainBranch.of('main-owner', '200001', 'org-a', null), isNull);
    });

    test('an organization without a limit allows only the main branch', () {
      final m = MainBranch.of('main-owner', '200001', 'org-a', {...org, 'branchLimit': null})!;
      expect(m.limit, 1);
      expect(m.full, isTrue);
    });

    test('is full once its branches reach the limit', () {
      final m = MainBranch.of('main-owner', '200001', 'org-a', {...org, 'branchLimit': 2})!;
      expect(m.full, isTrue);
    });
  });

  group('a new branch', () {
    test('is named after its organization', () {
      expect(branchFacilityName(' Bank ', ' Rimal '), 'Bank · Rimal');
    });

    test('needs a name, a mobile number and a first password', () {
      expect(branchDraftProblem(_draft(), orgName: 'Bank'), isNull);
      expect(branchDraftProblem(_draft(phone: '+970 59 900 0002'), orgName: 'Bank'), isNull);
      expect(branchDraftProblem(_draft(name: '  ')), 'Enter the branch name.');
      expect(branchDraftProblem(_draft(name: 'x' * 61)), 'The branch name is too long.');
      expect(branchDraftProblem(_draft(name: 'x' * 60), orgName: 'y' * 60), 'The branch name is too long.');
      expect(branchDraftProblem(_draft(address: 'a' * 201)), 'The address is too long.');
      expect(branchDraftProblem(_draft(phone: '12345')), 'Enter a valid 059 or 056 mobile number.');
      expect(branchDraftProblem(_draft(password: 'short')), 'The password needs 8 characters or more.');
    });

    test('gets a six-digit facility number', () {
      final r = Random(7);
      for (var i = 0; i < 500; i++) {
        expect(newFacilityNumber(r), matches(RegExp(r'^[1-9][0-9]{5}$')));
      }
    });
  });

  testWidgets('the branches panel shows the plan and stops adding at the limit', (tester) async {
    var added = 0;
    Future<void> pump(VoidCallback? onAdd) => tester.pumpWidget(_app(Scaffold(
          body: BranchesPanelView(name: 'Bank', count: 2, limit: 3, cards: const [], onAdd: onAdd),
        )));
    await pump(() => added++);
    expect(find.text('Branches: 2 of 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-branch')));
    expect(added, 1);

    await pump(null);
    expect(find.text('Your plan has no more branches. Ask the administrator to raise it.'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byKey(const ValueKey('add-branch')));
    expect(button.onPressed, isNull);
  });

  testWidgets('the main branch cannot be stopped from its card; others can', (tester) async {
    var switched = 0;
    await tester.pumpWidget(_app(Scaffold(
      body: Column(children: [
        const BranchManageCard(isMain: true, active: true, card: Text('Main')),
        BranchManageCard(isMain: false, active: true, onSwitch: () => switched++, card: const Text('Rimal')),
        BranchManageCard(isMain: false, active: false, onSwitch: () => switched++, card: const Text('Nasr')),
      ]),
    )));
    expect(find.text('Main branch · this account'), findsOneWidget);
    expect(find.text('Stop branch'), findsOneWidget);
    expect(find.text('Resume branch'), findsOneWidget);
    await tester.tap(find.text('Stop branch'));
    expect(switched, 1);
  });

  testWidgets('management tabs switch between staff and branches', (tester) async {
    var tab = 0;
    await tester.pumpWidget(_app(Scaffold(
      body: StatefulBuilder(builder: (_, set) => ManagementTabs(selected: tab, onSelect: (i) => set(() => tab = i))),
    )));
    expect(find.text('Staff'), findsOneWidget);
    expect(find.text('Branches'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('management-tab-1')));
    expect(tab, 1);
  });

  group('adding a branch', () {
    testWidgets('checks the form before saving anything', (tester) async {
      var saves = 0;
      await tester.pumpWidget(_app(FacilityAddBranchScreen(org: _org, save: (_) async {
        saves++;
        return const BranchAdded('200003');
      })));
      await tester.tap(find.byKey(const ValueKey('save-branch')));
      await tester.pumpAndSettle();
      expect(find.text('Required'), findsOneWidget);
      expect(find.text('Enter a valid 059 or 056 mobile number.'), findsOneWidget);
      expect(find.text('The password needs 8 characters or more.'), findsOneWidget);
      expect(saves, 0);
    });

    testWidgets('saves the branch and shows the login to hand over', (tester) async {
      BranchDraft? saved;
      await tester.pumpWidget(_app(FacilityAddBranchScreen(org: _org, save: (d) async {
        saved = d;
        return const BranchAdded('200003');
      })));
      await tester.enterText(find.byKey(const ValueKey('branch-name')), ' Rimal ');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('branch-address')), 'Omar St');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('branch-phone')), '0599000002');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('branch-password')), 'secret12');
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Citizens will see: Bank · Rimal'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('save-branch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-branch')));
      await tester.pumpAndSettle();
      // Asked first.
      expect(find.text('Add this branch?'), findsOneWidget);
      expect(saved, isNull);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(saved!.branchName, ' Rimal ');
      expect(saved!.phone, '0599000002');
      expect(find.text('Branch added'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('0599000002')), findsOneWidget);
      expect(find.descendant(of: dialog, matching: find.text('200003')), findsOneWidget);
    });

    testWidgets('says why a branch was not added', (tester) async {
      await tester.pumpWidget(_app(FacilityAddBranchScreen(org: _org, save: (_) async {
        throw StateError('This mobile number already has an account.');
      })));
      await tester.enterText(find.byKey(const ValueKey('branch-name')), 'Rimal');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('branch-phone')), '0599000002');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('branch-password')), 'secret12');
      await tester.pump();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('save-branch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-branch')));
      await tester.pumpAndSettle();
      // The form was accepted: no field or form message.
      expect(find.text('Required'), findsNothing);
      expect(find.text('Enter a valid 059 or 056 mobile number.'), findsNothing);
      expect(find.text('The password needs 8 characters or more.'), findsNothing);
      expect(find.byKey(const ValueKey('branch-error')), findsNothing);
      expect(find.text('Add this branch?'), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(find.text('This mobile number already has an account.'), findsOneWidget);
      expect(find.text('Branch added'), findsNothing);
    });
  });

  group('first password', () {
    testWidgets('must be new and typed twice the same', (tester) async {
      var calls = 0;
      await tester.pumpWidget(_app(FacilityNewPasswordScreen(replace: (_, __) async => calls++)));
      await tester.enterText(find.byKey(const ValueKey('first-password')), 'secret12');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'secret12');
      await tester.enterText(find.byKey(const ValueKey('new-password-again')), 'other');
      await tester.tap(find.byKey(const ValueKey('save-password')));
      await tester.pumpAndSettle();
      expect(find.text('Choose a password different from the first one.'), findsOneWidget);
      expect(find.text('The passwords do not match.'), findsOneWidget);
      expect(calls, 0);
    });

    testWidgets('once replaced, opens the branch', (tester) async {
      String? got;
      await tester.pumpWidget(_app(
        FacilityNewPasswordScreen(replace: (current, next) async => got = '$current>$next'),
        routes: {'facility_home_screen': (_) => const Text('branch home')},
      ));
      await tester.enterText(find.byKey(const ValueKey('first-password')), 'secret12');
      await tester.enterText(find.byKey(const ValueKey('new-password')), 'mine-1234');
      await tester.enterText(find.byKey(const ValueKey('new-password-again')), 'mine-1234');
      await tester.tap(find.byKey(const ValueKey('save-password')));
      await tester.pumpAndSettle();
      expect(got, 'secret12>mine-1234');
      expect(find.text('branch home'), findsOneWidget);
    });
  });

  testWidgets('a citizen sees the other branches and how many wait', (tester) async {
    var opened = '';
    await tester.pumpWidget(_app(Scaffold(
      body: OtherBranchesView(orgName: 'Bank', branches: [
        (label: 'Rimal', open: true, waiting: 14, onTap: () => opened = 'Rimal'),
        (label: 'Nasr', open: true, waiting: 0, onTap: () {}),
        (label: 'Tal', open: false, waiting: null, onTap: () {}),
      ]),
    )));
    expect(find.text('Other branches of Bank'), findsOneWidget);
    expect(find.text('14 waiting'), findsOneWidget);
    expect(find.text('No one waiting'), findsOneWidget);
    expect(find.text('Closed now'), findsOneWidget);
    await tester.tap(find.text('Rimal'));
    expect(opened, 'Rimal');
  });

  test('Arabic reads the new branch texts', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(tr('Branches: 2 of 5'), 'الفروع: 2 من 5');
    expect(tr('Management'), 'الإدارة');
    expect(tr('14 waiting'), '14 ينتظرون');
    expect(tr('Other branches of Bank'), 'فروع أخرى لـBank');
    AppLanguage.locale.value = const Locale('en');
  });
}
