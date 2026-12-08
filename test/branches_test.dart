import 'package:first_project/l10n/app_language.dart';
import 'package:first_project/services/facility_groups.dart';
import 'package:first_project/services/organization_service.dart';
import 'package:first_project/services/queue_floors.dart';
import 'package:first_project/services/work_hours.dart';
import 'package:first_project/services/booking_hours.dart';
import 'package:first_project/services/booking_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

MapEntry<String, Map<String, dynamic>> f(String id, String name,
        {String? org, String orgName = '', String branch = ''}) =>
    MapEntry(id, {
      'name': name,
      if (org != null) 'orgId': org,
      if (orgName.isNotEmpty) 'orgName': orgName,
      if (branch.isNotEmpty) 'branchName': branch,
    });

void main() {
  group('citizen list groups branches', () {
    test('an organization with two branches is one card', () {
      final list = groupByOrganization([
        f('100001', 'بلدية غزة'),
        f('100002', 'مستشفى الأمل · الرمال', org: 'o1', orgName: 'مستشفى الأمل', branch: 'الرمال'),
        f('100003', 'بنك فلسطين'),
        f('100004', 'مستشفى الأمل · تل الهوى', org: 'o1', orgName: 'مستشفى الأمل', branch: 'تل الهوى'),
      ]);
      expect(list.map((e) => e.isGroup ? 'org:${e.orgId}' : e.id),
          ['100001', 'org:o1', '100003']);
      final org = list[1];
      expect(org.orgName, 'مستشفى الأمل');
      expect(org.branchIds, ['100002', '100004']);
    });

    test('one listed branch shows as an ordinary facility', () {
      final list = groupByOrganization([
        f('100002', 'مستشفى الأمل · الرمال', org: 'o1', orgName: 'مستشفى الأمل'),
        f('100001', 'بلدية غزة'),
      ]);
      expect(list.every((e) => !e.isGroup), isTrue);
      expect(list.first.id, '100002');
    });

    test('search finds a branch by organization or branch name', () {
      final data = f('1', 'x', org: 'o', orgName: 'Al Amal', branch: 'Rimal').value;
      expect(facilityMatches(data, 'amal'), isTrue);
      expect(facilityMatches(data, 'rimal'), isTrue);
      expect(facilityMatches(data, 'bank'), isFalse);
      expect(facilityMatches(data, ''), isTrue);
    });
  });

  test('floors are trimmed, unique and at most 20', () {
    expect(cleanFloors([' الأرضي ', 'الأول', 'الأرضي', '', 7, null]), ['الأرضي', 'الأول']);
    expect(cleanFloors(List.generate(30, (i) => 'F$i')).length, 20);
    expect(cleanFloors(['x' * 41]), isEmpty);
  });

  test('branch summary counts open queues, tickets and floors', () {
    final sum = BranchSummary.of([
      {'isActive': true, 'archived': false, 'floor': 'الأول'},
      {'isActive': false, 'archived': false, 'floor': 'الثاني'},
      {'isActive': true, 'archived': true, 'floor': 'الثالث'},
      {'isActive': true, 'archived': false, 'floor': 'الأول'},
    ], [
      {'status': 'waiting'}, {'status': 'waiting'}, {'status': 'called'},
    ]);
    expect(sum.allQueues, 3);
    expect(sum.activeQueues, 2);
    expect(sum.waiting, 2);
    expect(sum.called, 1);
    expect(sum.floors, ['الأول', 'الثاني']);
  });

  test('branch label prefers the branch name', () {
    expect(branchLabel({'name': 'مستشفى الأمل · الرمال', 'branchName': 'الرمال'}), 'الرمال');
    expect(branchLabel({'name': 'بلدية غزة'}), 'بلدية غزة');
  });

  test('Arabic for the branch and floor screens', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(tr('Floors (3)'), 'الطوابق (3)');
    expect(tr('4 branches · Choose the closest'), '4 فروع · اختر الأقرب');
    expect(tr('Go to window 3 now. · الطابق الأول · مستشفى الأمل'),
        'توجّه إلى الشباك 3 الآن. · الطابق الأول · مستشفى الأمل');
    AppLanguage.locale.value = const Locale('en');
  });

  group('working hours and booking hours', () {
    test('read from the facility, set together', () {
      expect(WorkHours.of({'workStartMinutes': 480, 'workEndMinutes': 840})?.label, '8:00 AM – 2:00 PM');
      expect(WorkHours.of({'workStartMinutes': 480}), isNull);
      expect(WorkHours.of({'workStartMinutes': 480, 'workEndMinutes': 500}), isNull);
      expect(WorkHours.of(null), isNull);
    });
    test('booking hours must sit inside working hours', () {
      const w = WorkHours(480, 840);
      expect(w.contains(480, 810), isTrue);
      expect(w.contains(840, 1140), isFalse);
      expect(w.contains(450, 600), isFalse);
    });
    test('working hours cannot shrink past a queue', () {
      expect(WorkHours.outside(const WorkHours(480, 720),
          [('Documents', 480, 810), ('Payments', 480, 700)]), ['Documents']);
    });
    test('Arabic labels', () {
      AppLanguage.locale.value = const Locale('ar');
      expect(tr('Working hours: 8:00 AM – 2:00 PM'), 'ساعات العمل: 8:00 ص – 2:00 م');
      expect(tr('Booking hours: 08:00 ص – 01:30 م'), 'وقت الحجز: 08:00 ص – 01:30 م');
      AppLanguage.locale.value = const Locale('en');
    });
  });

  group('booking hours limit when a booking can be made', () {
    final q = {
      'bookingOpensMinutes': 480, 'bookingClosesMinutes': 720,
      'startsAtMinutes': 480, 'endsAtMinutes': 840, 'capacity': 40,
      'arrivalMinutes': 15, 'noticeMinutes': 15, 'bookAheadDays': 1,
      'openDays': [1, 2, 3, 4, 5, 6, 7],
    };
    // December: the facility is two hours ahead of UTC.
    final before = DateTime.utc(2026, 12, 8, 5); // 07:00 there
    final during = DateTime.utc(2026, 12, 8, 7); // 09:00
    final after = DateTime.utc(2026, 12, 8, 11); // 13:00
    test('open only between its hours', () {
      expect(BookingHours.closedReason(q, before), 'Booking opens at 8:00 AM');
      expect(BookingHours.closedReason(q, during), isNull);
      expect(BookingHours.closedReason(q, after),
          'Booking has closed for today. It opens at 8:00 AM');
      expect(BookingHours.closedReason({'startsAtMinutes': 480}, before), isNull);
    });
    test('a booking outside them is refused, even for tomorrow', () {
      expect(() => SlotPlan.plan(queue: q, now: after, dayOffset: 1),
          throwsA(isA<StateError>().having((e) => e.message, 'message',
              'Booking has closed for today. It opens at 8:00 AM.')));
      final plan = SlotPlan.plan(queue: q, now: during, dayOffset: 0);
      // Arrival times still run through the working day, not the booking hours.
      expect(plan.slot.isAfter(during), isTrue);
      expect(SlotPlan.plan(queue: q, now: during, dayOffset: 1).slot.toUtc().hour, 6);
    });
    test('Arabic', () {
      AppLanguage.locale.value = const Locale('ar');
      expect(tr('Booking opens at 8:00 AM.'), 'يبدأ الحجز الساعة 8:00 ص');
      expect(tr('Booking has closed for today. It opens at 8:00 AM.'),
          'انتهى وقت الحجز اليوم، ويبدأ الساعة 8:00 ص');
      AppLanguage.locale.value = const Locale('en');
    });
  });
}
