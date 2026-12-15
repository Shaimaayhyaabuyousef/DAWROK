import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/facility_credit_screen.dart';
import 'package:first_project/services/credit_service.dart';
import 'package:first_project/services/support_contact.dart';
import 'package:first_project/services/work_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _settings = BillingSettings(
  unitPrice: 5,
  currency: 'ILS',
  packages: [30, 100, 300],
  methods: {PayMethod.palpay: '0599 000 111', PayMethod.bank: 'PS92 PALS 0000 1234'},
  whatsapp: '0599000333',
  phone: '0599000333',
);

TopupDraft _draft({int units = 30, PayMethod method = PayMethod.palpay, String ref = 'pp-1234', String payer = 'Sara'}) =>
    TopupDraft(units: units, method: method, reference: ref, payer: payer);

Widget _app(Widget home) => MaterialApp(home: home);

// The page's list, not the text fields' own scrollables.
final _page = find.byType(Scrollable).first;

void main() {
  setUp(() => AppLanguage.locale.value = const Locale('en'));

  group('credit', () {
    test('a unit opens a day and every further 150 tickets', () {
      expect(Credit.due(0), isTrue);
      expect(Credit.due(1), isFalse);
      expect(Credit.due(149), isFalse);
      expect(Credit.due(150), isTrue);
      expect(Credit.due(151), isFalse);
      expect(Credit.due(300), isTrue);
    });

    test('estimates days left and when it is low', () {
      expect(Credit.daysLeft(42, 3), 14);
      expect(Credit.daysLeft(5, 0), 5);
      expect(Credit.lowAt(3), 9);
      expect(Credit.lowAt(0), 3);
      expect(creditLevel(0, 3), CreditLevel.empty);
      expect(creditLevel(9, 3), CreditLevel.low);
      expect(creditLevel(10, 3), CreditLevel.ok);
    });

    test('keeps transaction numbers as the rules do', () {
      expect(Credit.reference(' pp 12-34 '), 'PP12-34');
      expect(Credit.reference('٤٥٦٧٨'), '45678');
      expect(Credit.validReference('PP12-34'), isTrue);
      expect(Credit.validReference('PP1'), isFalse);
      expect(Credit.validReference('PP#1234'), isFalse);
      expect(Credit.transferCode('200001'), 'DWK-200001');
      expect(Credit.money(150, 'ILS'), '150 ₪');
      expect(Credit.money(7.5, 'USD'), r'7.50 $');
    });

    test('reads the administrator settings', () {
      final s = BillingSettings.from({
        'unitPrice': 5,
        'currency': 'ILS',
        'packages': [300, 30, 'x', -1, 100],
        'methods': {'palpay': ' 0599 ', 'jawwalpay': '', 'bank': 'PS92'},
        'whatsapp': '0599000333',
      })!;
      expect(s.packages, [30, 100, 300]);
      expect(s.methods.keys.toList(), [PayMethod.palpay, PayMethod.bank]);
      expect(s.methods[PayMethod.palpay], '0599');
      expect(s.price(100), 500);
      expect(s.canRecharge, isTrue);
      expect(BillingSettings.from(null), isNull);
      expect(BillingSettings.from({'unitPrice': 5, 'packages': [30], 'methods': {}})!.canRecharge, isFalse);
      expect(BillingSettings.from({'unitPrice': 0, 'packages': [30], 'methods': {'palpay': '1'}})!.canRecharge, isFalse);
    });

    test('checks a recharge before sending it', () {
      expect(topupProblem(_draft(), _settings), isNull);
      expect(topupProblem(_draft(units: 50), _settings), 'Choose a package.');
      expect(topupProblem(_draft(method: PayMethod.jawwalpay), _settings), 'Choose how you paid.');
      expect(topupProblem(_draft(ref: '12'), _settings), startsWith('Enter the transaction number'));
      expect(topupProblem(_draft(payer: '  '), _settings), 'Enter the name or number you paid from.');
      expect(topupProblem(_draft(payer: 'x' * 81), _settings), 'The payer name is too long.');
    });

    test('lists requests newest first, unsent times first', () {
      TopupRequest r(String id, int? day) => TopupRequest.from(id, {
            'units': 30,
            'status': 'pending',
            if (day != null) 'createdAt': Timestamp.fromDate(DateTime.utc(2026, 12, day)),
          });
      final list = [r('a', 1), r('b', 3), r('c', null), r('d', 2)]..sort(TopupRequest.newestFirst);
      expect(list.map((x) => x.id), ['c', 'b', 'd', 'a']);
      expect(TopupRequest.from('x', {'status': 'rejected', 'reason': 'No transfer'}).status, TopupStatus.rejected);
      expect(TopupRequest.from('x', {'method': 'palpay'}).method, PayMethod.palpay);
    });
  });

  test('support links', () {
    expect(SupportContact.digits('0599 000 333'), '970599000333');
    expect(SupportContact.digits('+970 599 000 333'), '970599000333');
    expect(SupportContact.digits('00970599000333'), '970599000333');
    expect(SupportContact.whatsapp('0599000333', text: 'DWK-1').toString(), 'https://wa.me/970599000333?text=DWK-1');
    expect(SupportContact.whatsapp(''), isNull);
    expect(SupportContact.call('0599 000 333').toString(), 'tel:0599000333');
    expect(SupportContact.call('12'), isNull);
  });

  group('credit notices', () {
    final now = DateTime.utc(2026, 12, 15, 10);
    final queues = {
      'window_1': {'service': 'Accounts', 'isActive': true, 'archived': false},
      'window_2': {'service': 'Loans', 'isActive': true, 'archived': false},
    };
    List<WorkNotice> build({Map<String, dynamic>? credit, List<(String, Map<String, dynamic>)> topups = const [], String? queueId}) =>
        WorkNotifications.build(queues: queues, bookings: const [], now: now, queueId: queueId, credit: credit, topups: topups);

    test('tell the facility its credit is low or gone', () {
      expect(build(credit: {'balance': 40}), isEmpty);
      final low = build(credit: {'balance': 5, 'updatedAt': Timestamp.fromDate(now)});
      expect(low.single.kind, WorkNoticeKind.creditLow);
      expect(low.single.body, '5 units left. Recharge before new bookings stop.');
      expect(build(credit: {'balance': 0}).single.kind, WorkNoticeKind.creditEmpty);
    });

    test('tell the facility when a recharge is decided', () {
      final at = Timestamp.fromDate(now.subtract(const Duration(hours: 1)));
      final list = build(topups: [
        ('a', {'status': 'approved', 'units': 100, 'decidedAt': at}),
        ('b', {'status': 'rejected', 'reason': 'No transfer with this number.', 'decidedAt': at}),
        ('c', {'status': 'pending'}),
        ('d', {'status': 'approved', 'units': 30, 'decidedAt': Timestamp.fromDate(now.subtract(const Duration(days: 9)))}),
      ]);
      expect(list.map((n) => n.kind), containsAll([WorkNoticeKind.topupApproved, WorkNoticeKind.topupRejected]));
      expect(list, hasLength(2));
      expect(list.firstWhere((n) => n.kind == WorkNoticeKind.topupApproved).body, '100 units were added to your credit');
      expect(list.firstWhere((n) => n.kind == WorkNoticeKind.topupRejected).body, 'Reason: No transfer with this number.');
    });

    test('a booking DAWROK cancelled is shown to the facility', () {
      final list = WorkNotifications.build(queues: queues, now: now, bookings: [
        ('b1', {'queueId': 'window_1', 'queuePosition': 7, 'status': 'cancelled', 'cancelledBy': 'admin',
          'closedAt': Timestamp.fromDate(now.subtract(const Duration(hours: 1)))}),
      ]);
      expect(list.single.kind, WorkNoticeKind.adminCancelled);
      expect(list.single.body, 'Ticket 7 in Accounts was cancelled by the DAWROK administration');
      AppLanguage.locale.value = const Locale('ar');
      expect(tr(list.single.body), 'ألغت إدارة دَوْرُك التذكرة 7 في Accounts');
      AppLanguage.locale.value = const Locale('en');
    });

    test('are not shown to staff', () {
      expect(build(credit: {'balance': 0}, queueId: 'window_1'), isEmpty);
    });
  });

  testWidgets('the home card warns when credit runs out', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_app(Scaffold(
      body: Column(children: [
        CreditSummary(balance: 42, activeQueues: 3, onTap: () => opened++),
        const CreditSummary(balance: 4, activeQueues: 3),
        const CreditSummary(balance: 0, activeQueues: 3),
      ]),
    )));
    expect(find.text('Credit: 42 units'), findsOneWidget);
    expect(find.text('Enough for about 14 days'), findsOneWidget);
    expect(find.text('Running low. Recharge soon.'), findsOneWidget);
    expect(find.text('New bookings are paused. Recharge now.'), findsOneWidget);
    await tester.tap(find.text('Credit: 42 units'));
    expect(opened, 1);
  });

  testWidgets('the credit screen shows the balance, the rules and the requests', (tester) async {
    var recharge = 0;
    await tester.pumpWidget(_app(CreditView(
      balance: 0,
      activeQueues: 2,
      settings: _settings,
      onRecharge: () => recharge++,
      requests: [
        TopupRequest.from('palpay_PP1', {'units': 100, 'amount': 500, 'currency': 'ILS', 'method': 'palpay', 'reference': 'PP1', 'status': 'pending'}),
        TopupRequest.from('bank_B2', {'units': 30, 'amount': 150, 'currency': 'ILS', 'method': 'bank', 'reference': 'B2', 'status': 'rejected', 'reason': 'Wrong amount'}),
      ],
    )));
    expect(find.byKey(const ValueKey('credit-balance')), findsOneWidget);
    expect(find.textContaining('Credit has run out'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('recharge')));
    expect(recharge, 1);
    await tester.scrollUntilVisible(find.text('Reason: Wrong amount'), 200);
    expect(find.text('Under review'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('100 units · 500 ₪'), findsOneWidget);
  });

  testWidgets('without settings the facility is told to contact support', (tester) async {
    await tester.pumpWidget(_app(const CreditView(balance: 10, activeQueues: 1, settings: null, requests: [])));
    expect(find.text('Recharging is not available right now. Contact support.'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(find.byKey(const ValueKey('recharge')));
    expect(button.onPressed, isNull);
  });

  group('a recharge request', () {
    testWidgets('is checked before it is sent', (tester) async {
      var sent = 0;
      await tester.pumpWidget(_app(FacilityTopupScreen(
        settings: _settings,
        facilityNumber: '200001',
        send: (_) async => sent++,
      )));
      expect(find.text('DWK-200001'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('send-topup')), 200, scrollable: _page);
      await tester.tap(find.byKey(const ValueKey('send-topup')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('topup-error')), findsOneWidget);
      expect(sent, 0);
    });

    testWidgets('sends the package, the method and the transaction number', (tester) async {
      TopupDraft? got;
      await tester.pumpWidget(_app(FacilityTopupScreen(
        settings: _settings,
        facilityNumber: '200001',
        send: (d) async => got = d,
      )));
      await tester.tap(find.byKey(const ValueKey('package-100')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('method-bank')));
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('topup-reference')), 200, scrollable: _page);
      await tester.enterText(find.byKey(const ValueKey('topup-reference')), 'trx 5512');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('topup-payer')), 'Gaza Municipality');
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('send-topup')), 200, scrollable: _page);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('send-topup')));
      await tester.pumpAndSettle();
      expect(find.text('Send recharge request?'), findsOneWidget);
      expect(find.text('100 units · 500 ₪'), findsOneWidget);
      expect(got, isNull);
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(got!.units, 100);
      expect(got!.method, PayMethod.bank);
      expect(Credit.reference(got!.reference), 'TRX5512');
      expect(find.text('Request sent'), findsOneWidget);
    });

    testWidgets('says why it was not sent', (tester) async {
      await tester.pumpWidget(_app(FacilityTopupScreen(
        settings: _settings,
        facilityNumber: '200001',
        send: (_) async => throw StateError('The request was not sent. This transaction number may have been sent before, or the prices changed. Check it and try again.'),
      )));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('topup-reference')), 200, scrollable: _page);
      await tester.enterText(find.byKey(const ValueKey('topup-reference')), 'PP1234');
      await tester.pump();
      await tester.enterText(find.byKey(const ValueKey('topup-payer')), 'Sara');
      await tester.pump();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('send-topup')), 200, scrollable: _page);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('send-topup')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.textContaining('may have been sent before'), findsOneWidget);
      expect(find.text('Request sent'), findsNothing);
    });
  });

  test('Arabic reads the credit texts', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(tr('Credit: 42 units'), 'الرصيد: 42 وحدة');
    expect(tr('100 units'), '100 وحدة');
    expect(tr('Enough for about 14 days'), 'يكفي نحو 14 يوم');
    expect(tr('5 units left. Recharge before new bookings stop.'), 'الرصيد المتبقي 5 وحدة. اشحن قبل أن تتوقف الحجوزات الجديدة.');
    expect(tr('This facility is not taking new bookings right now.'), 'هذه المنشأة لا تستقبل حجوزات جديدة حاليًا.');
    expect(tr('Reason: Wrong amount'), 'السبب: Wrong amount');
    AppLanguage.locale.value = const Locale('en');
  });
}
