import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:first_project/pages/absence_button.dart';
import 'package:first_project/pages/queue_ticket_screen.dart';
import 'package:first_project/services/booking_cancellation.dart';
import 'package:first_project/services/booking_order.dart';
import 'package:first_project/services/booking_service.dart';
import 'package:first_project/services/queue_policy.dart';
import 'package:first_project/services/queue_operations_service.dart';
import 'package:first_project/services/queue_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 18 Nov 2026, 07:00 in the facility (UTC+2 in winter).
  final now = DateTime.utc(2026, 11, 18, 5);

  group('arrival windows', () {
    test('15-minute windows spread capacity one by one', () {
      DateTime? at(int reserved) => QueueSchedule.nextBooking(
        start: 480, end: 540, capacity: 4, reserved: reserved,
        now: now, arrival: 15,
      );
      expect(at(0), DateTime.utc(2026, 11, 18, 6));
      expect(at(1), DateTime.utc(2026, 11, 18, 6, 15));
      expect(at(3), DateTime.utc(2026, 11, 18, 6, 45));
    });

    test('an hour-long window must fit before closing', () {
      final slots = QueueSchedule.availableSlots(490, 600, now, arrival: 60);
      // 08:10–09:10 fits; 09:10–10:10 would pass 10:00.
      expect(slots, [DateTime.utc(2026, 11, 18, 6, 10)]);
    });

    test('5-minute windows start on five-minute marks', () {
      final slots = QueueSchedule.availableSlots(482, 505, now, arrival: 5);
      // 08:05, 08:10, 08:15, 08:20 (08:25–08:30 would pass 08:25).
      expect(slots.length, 4);
      expect(slots.first, DateTime.utc(2026, 11, 18, 6, 5));
    });

    test('30-minute windows keep the earlier behaviour', () {
      expect(QueueSchedule.availableSlots(480, 600, now).length, 4);
    });
  });

  group('booking days', () {
    test('tomorrow is a facility day, not a UTC day', () {
      final tomorrow = QueueSchedule.dayFrom(now, 1);
      expect(QueueSchedule.dayKey(tomorrow), '20261119');
      expect(
        QueueSchedule.nextBooking(
          start: 480, end: 600, capacity: 8, reserved: 0,
          now: now, day: tomorrow,
        ),
        DateTime.utc(2026, 11, 19, 6),
      );
      expect(QueueSchedule.weekday(tomorrow), DateTime.thursday);
    });

    test('a slot plan respects days ahead and working days', () {
      final queue = {
        'startsAtMinutes': 480, 'endsAtMinutes': 600, 'capacity': 8,
        'arrivalMinutes': 30, 'bookAheadDays': 2,
        'openDays': [1, 2, 3, 4, 6, 7], // closed on Friday
      };
      expect(
        SlotPlan.plan(queue: queue, now: now, dayOffset: 1).dayKey,
        '20261119',
      );
      // 20 Nov 2026 is a Friday.
      expect(
        () => SlotPlan.plan(queue: queue, now: now, dayOffset: 2),
        throwsStateError,
      );
      expect(
        () => SlotPlan.plan(queue: queue, now: now, dayOffset: 3),
        throwsStateError,
      );
    });

    test('a citizen with a ticket in that window is moved and told', () {
      final queue = {
        'startsAtMinutes': 480, 'endsAtMinutes': 600, 'capacity': 8,
      };
      final plan = SlotPlan.plan(
        queue: queue, now: now, dayOffset: 0,
        daily: const {'reserved': 0},
        heldSlots: {'0600'},
      );
      expect(plan.moved, isTrue);
      // Default windows are 15 minutes long.
      expect(plan.slot, DateTime.utc(2026, 11, 18, 6, 15));
    });
  });

  group('chosen arrival windows', () {
    final queue = {
      'startsAtMinutes': 480, 'endsAtMinutes': 600, 'capacity': 8,
      'arrivalMinutes': 15,
    };

    test('the earliest window keeps the facility notice', () {
      // 07:50 in the facility; with 30 minutes notice the first window is 08:30.
      final at = DateTime.utc(2026, 11, 18, 5, 50);
      final plan = SlotPlan.plan(queue: queue, now: at, dayOffset: 0, daily: const {});
      expect(plan.slot, DateTime.utc(2026, 11, 18, 6, 30));
      final hour = SlotPlan.plan(
          queue: {...queue, 'noticeMinutes': 60}, now: at, dayOffset: 0, daily: const {});
      expect(hour.slot, DateTime.utc(2026, 11, 18, 7));
    });

    test('capacity is spread over the windows and full windows are skipped', () {
      // 8 places over eight 15-minute windows: one place each.
      final options = SlotPlan.options(
          queue: queue, now: now, dayOffset: 0, daily: const {'slots': {'0600': 1}});
      expect(options.first.slot, DateTime.utc(2026, 11, 18, 6, 15));
      expect(options.every((o) => o.left == 1), isTrue);
      expect(options.length, 7);
    });

    test('a citizen may choose a later window, but not a full one', () {
      final later = DateTime.utc(2026, 11, 18, 7, 30);
      final plan = SlotPlan.plan(
          queue: queue, now: now, dayOffset: 0, daily: const {}, wanted: later);
      expect(plan.slot, later);
      expect(
        () => SlotPlan.plan(queue: queue, now: now, dayOffset: 0,
            daily: const {'slots': {'0730': 1}}, wanted: later),
        throwsStateError,
      );
    });

    test('extra reward places are not limited per window', () {
      final options = SlotPlan.options(queue: queue, now: now, dayOffset: 0,
          daily: const {'slots': {'0600': 1}}, extra: true);
      expect(options.first.slot, DateTime.utc(2026, 11, 18, 6));
    });

    test('notice defaults to 30 minutes and ignores unknown values', () {
      expect(QueuePolicy.of({}).noticeMinutes, 30);
      expect(QueuePolicy.of({'noticeMinutes': 45}).noticeMinutes, 30);
      expect(QueuePolicy.of({'noticeMinutes': 60}).noticeMinutes, 60);
    });
  });

  group('a free counter is never left idle', () {
    final due = Timestamp.fromDate(DateTime.utc(2026, 11, 18, 4, 45));
    final later = Timestamp.fromDate(DateTime.utc(2026, 11, 18, 5, 30));
    Map<String, dynamic> t(Timestamp slot, int pos, {bool arrived = false}) => {
          'status': 'waiting', 'slotStart': slot, 'queuePosition': pos,
          'postponements': 0, if (arrived) 'arrivedAt': slot,
        };

    test('a due ticket is called first', () {
      expect(
        QueueOperationsService.nextTicket(
            {'a': t(later, 1, arrived: true), 'b': t(due, 2)}, now),
        'b',
      );
    });

    test('with nobody due, a citizen already at the facility is called early', () {
      expect(
        QueueOperationsService.nextTicket(
            {'a': t(later, 1), 'b': t(later, 2, arrived: true)}, now),
        'b',
      );
    });

    test('with nobody due or present there is nothing to call', () {
      expect(QueueOperationsService.nextTicket({'a': t(later, 1)}, now), isNull);
    });
  });

  test('queue policy defaults and limits', () {
    final p = QueuePolicy.of({'arrivalMinutes': 20, 'graceMinutes': 90,
      'bookAheadDays': 12, 'openDays': <int>[]});
    expect(p.arrivalMinutes, 15);
    expect(p.graceMinutes, 60);
    expect(p.bookAheadDays, 7);
    expect(p.openDays, QueuePolicy.allDays);
  });

  test('postponed tickets go to the end in the order they were postponed', () {
    final slot = Timestamp.fromDate(DateTime.utc(2026, 11, 18, 6));
    final normal = {'slotStart': slot, 'queuePosition': 9, 'postponements': 0};
    final first = {'slotStart': slot, 'queuePosition': 2, 'postponements': 1,
      'postponedTo': 10};
    final second = {'slotStart': slot, 'queuePosition': 1, 'postponements': 1,
      'postponedTo': 11};
    final rows = [('b', second), ('a', first), ('n', normal)]
      ..sort((x, y) => compareBookingRows(x.$2, x.$1, y.$2, y.$1));
    expect(rows.map((r) => r.$1), ['n', 'a', 'b']);
  });

  test('absence waits for the arrival window and the grace time', () {
    final slot = DateTime.utc(2026, 11, 18, 6);
    // Called at the start of the window: absent only after window + grace.
    expect(AbsenceButton.dueAt(slot, slot, 30, 10),
        DateTime.utc(2026, 11, 18, 6, 40));
    // Called long after the window: grace counts from the call.
    final late = DateTime.utc(2026, 11, 18, 8);
    expect(AbsenceButton.dueAt(late, slot, 30, 10),
        DateTime.utc(2026, 11, 18, 8, 10));
  });

  test('service day ends with its closing time or the next day', () {
    final ticket = {'dayKey': '20261118', 'endsAtMinutes': 600};
    expect(BookingCancellation.shiftOver(ticket, now), isFalse);
    expect(BookingCancellation.shiftOver(ticket, DateTime.utc(2026, 11, 18, 8)),
        isTrue);
    expect(BookingCancellation.shiftOver({'dayKey': '20261117'}, now), isTrue);
    expect(BookingCancellation.shiftOver({'dayKey': '20261118'}, now), isFalse);
  });

  test('cancelling within 15 minutes of the arrival time is late', () {
    final ticket = {
      'slotStart': Timestamp.fromDate(DateTime.utc(2026, 11, 18, 6)),
    };
    expect(BookingCancellation.isLate(ticket, DateTime.utc(2026, 11, 18, 5, 44)),
        isFalse);
    expect(BookingCancellation.isLate(ticket, DateTime.utc(2026, 11, 18, 5, 45)),
        isTrue);
  });

  test('time left until the arrival window reads in hours and days', () {
    final t = DateTime.utc(2026, 12, 8, 12);
    expect(timeUntilArrival(t, t.subtract(const Duration(minutes: 25))), '~25 min');
    expect(timeUntilArrival(t, t.subtract(const Duration(minutes: 1122))), '~18 h 42 min');
    expect(timeUntilArrival(t, t.subtract(const Duration(hours: 51))), '~2 d 3 h');
    expect(timeUntilArrival(t, t.add(const Duration(minutes: 3))), 'Now');
  });
}
