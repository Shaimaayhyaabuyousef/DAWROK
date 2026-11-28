import 'package:first_project/pages/action_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<BuildContext> host(WidgetTester tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (c) {
        ctx = c;
        return const Scaffold();
      }),
    ));
    return ctx;
  }

  testWidgets('cancel returns false and confirm returns true', (tester) async {
    final ctx = await host(tester);

    var answer = confirmAction(ctx, title: 'Confirm booking?');
    await tester.pumpAndSettle();
    expect(find.text('Confirm booking?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);

    answer = confirmAction(ctx, title: 'Confirm booking?');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
  });

  testWidgets('success shows a green check and closes by itself', (tester) async {
    final ctx = await host(tester);
    final done = showSuccess(ctx, 'Booking confirmed successfully');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Booking confirmed successfully'), findsOneWidget);
    final check = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(check.backgroundColor, successGreen);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    await done;
    expect(find.text('Booking confirmed successfully'), findsNothing);
  });
}
