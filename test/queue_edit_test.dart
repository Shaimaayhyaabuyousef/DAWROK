import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/pages/facility_add_queue_sheet.dart';
import 'package:first_project/pages/facility_queue_store.dart';
import 'package:first_project/services/booking_hours.dart';
import 'package:first_project/services/queue_policy.dart';
import 'package:first_project/services/work_hours.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => AppLanguage.locale.value = const Locale('en'));

  const saved = FacilityQueue(
    windowNumber: 3,
    windowCount: 2,
    service: 'Appointments',
    counter: '',
    capacity: 40,
    rewardCapacity: 3,
    beneficiaries: 0,
    waitingMinutes: 20,
    shift: FacilityQueueShift.morning,
    startsAt: TimeOfDay(hour: 8, minute: 0),
    endsAt: TimeOfDay(hour: 14, minute: 0),
    isActive: true,
    floor: 'First floor',
    bookingHours: BookingHours(6 * 60, 22 * 60),
    about: 'Opening a current or savings account.',
    bring: 'ID card and proof of address.',
    policy: QueuePolicy(
      arrivalMinutes: 30,
      graceMinutes: 10,
      noticeMinutes: 60,
      bookAheadDays: 3,
      openDays: [1, 2, 3, 6, 7],
    ),
  );

  testWidgets('editing a queue opens with all its data and saves it as it was', (tester) async {
    tester.view.physicalSize = const Size(393, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FacilityQueueDraft? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showFacilityAddQueueSheet(
              context,
              editing: saved,
              floors: const ['Ground floor', 'First floor'],
              work: const WorkHours(8 * 60, 14 * 60),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Edit Queue'), findsOneWidget);
    expect(find.text('Save Changes'), findsOneWidget);
    expect(find.text('Create Queue'), findsNothing);
    // The saved data is already filled in.
    expect(find.text('Opening a current or savings account.'), findsOneWidget);
    expect(find.text('ID card and proof of address.'), findsOneWidget);
    expect(find.text('40'), findsWidgets);

    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final d = result!;
    expect(d.service, saved.service);
    expect(d.windowCount, saved.windowCount);
    expect(d.capacity, saved.capacity);
    expect(d.rewardCapacity, saved.rewardCapacity);
    expect(d.waitingMinutes, saved.waitingMinutes);
    expect(d.floor, saved.floor);
    expect(d.about, saved.about);
    expect(d.bring, saved.bring);
    expect(d.bookingHours!.opens, 6 * 60);
    expect(d.bookingHours!.closes, 22 * 60);
    expect(d.policy.arrivalMinutes, 30);
    expect(d.policy.graceMinutes, 10);
    expect(d.policy.noticeMinutes, 60);
    expect(d.policy.bookAheadDays, 3);
    expect(d.policy.openDays, [1, 2, 3, 6, 7]);
  });
}
