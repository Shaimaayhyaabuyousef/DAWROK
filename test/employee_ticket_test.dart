import 'package:first_project/pages/employee_ticket_result.dart';
import 'package:first_project/services/employee_work_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:first_project/services/ticket_code.dart';
import 'package:first_project/pages/queue_ticket_screen.dart';

void main() {
  test('manual and QR entry identify the same ticket within its queue', () {
    expect(employeeTicketCode(' #BK-123 ', 'f', 'q'), 'BK-123');
    expect(
      employeeTicketCode('DAWROK|ticket=BK-123|facility=f|queue=q', 'f', 'q'),
      'BK-123',
    );
    expect(
      () => employeeTicketCode(
        'DAWROK|ticket=t|facility=f|queue=other',
        'f',
        'q',
      ),
      throwsStateError,
    );
  });
  test('ambiguous and incomplete QR payloads cannot identify a booking', () {
    for (final code in [
      'DAWROK|ticket=a|ticket=b|facility=f|queue=q',
      'DAWROK|ticket=a|facility=f|queue=',
      'DAWROK|ticket=a&facility=f&queue=q',
    ]) {
      expect(() => employeeTicketCode(code, 'f', 'q'), throwsStateError);
    }
  });
  for (final width in [320.0, 393.0]) {
    testWidgets('both ticket results fit at width $width with enlarged text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: const ListViewResults(),
            ),
          ),
        ),
      );
      expect(find.text('Ticket matches #13'), findsOneWidget);
      expect(find.textContaining('not #13'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('ticket code', () {
    test('is four easy characters, the same for the same ticket', () {
      final a = TicketCode.of('2Cpjh4PjheyMLNo2R0rx');
      expect(a, hasLength(4));
      expect(a.split('').every(TicketCode.alphabet.contains), isTrue);
      expect(TicketCode.of('2Cpjh4PjheyMLNo2R0rx'), a);
    });

    test('differs between tickets', () {
      final codes = {for (var i = 0; i < 300; i++) TicketCode.of('ticket-$i')};
      expect(codes.length, greaterThan(290));
    });

    test('reads what the employee typed', () {
      expect(TicketCode.normalize(' #k7p4 '), 'K7P4');
      expect(TicketCode.normalize('k-7 p٤'), 'K7P4');
      expect(TicketCode.looksLikeCode('K7P4'), isTrue);
      expect(TicketCode.looksLikeCode('13'), isFalse);
      expect(TicketCode.looksLikeCode('K0P4'), isFalse);
    });

    testWidgets('is shown on the citizen ticket, under the QR', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: QueueTicketScreen(
          liveTicket: false,
          ticketNumber: 'ABC',
          queueNumber: 17,
          facilityName: 'Bank',
          idNumber: '123456789',
          createdAt: DateTime(2026, 11, 18, 7),
          estimatedWaiting: '10 min',
          qrPayload: 'DAWROK|ticket=BK-1|facility=f|queue=q',
        ),
      ));
      await tester.pump();
      final code = find.byKey(const ValueKey('ticket-code'), skipOffstage: false);
      expect(code, findsOneWidget);
      expect(find.descendant(of: code, matching: find.text(TicketCode.of('BK-1')), skipOffstage: false), findsOneWidget);
    });

    test('is found from the ticket QR', () {
      expect(TicketCode.idInQr('DAWROK|ticket=BK-1|facility=f|queue=q'), 'BK-1');
      expect(TicketCode.idInQr('DAWROK|facility=f|queue=q'), isNull);
    });
  });
}

class ListViewResults extends StatelessWidget {
  const ListViewResults({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: const [
      EmployeeTicketResult(
        match: {
          'queuePosition': 13,
          'ticketId': 'exampleVeryLongBookingIdentifier',
          'citizenName': 'Long beneficiary name',
          'service': 'Express service',
        },
      ),
      EmployeeTicketResult(
        failure:
            'This is ticket #15, not #13. Please wait for the called turn.',
      ),
    ],
  );

}
