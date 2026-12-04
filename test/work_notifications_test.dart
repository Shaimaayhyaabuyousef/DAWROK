import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:first_project/services/work_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 11, 18, 10);
  Timestamp at(int h, [int m = 0]) =>
      Timestamp.fromDate(DateTime.utc(2026, 11, 18, h, m));

  test('facility notifications come from its tickets', () {
    final list = WorkNotifications.build(
      now: now,
      queues: {
        'q1': {'service': 'Bread', 'capacity': 2},
        'q2': {'service': 'Flour', 'capacity': 10},
      },
      bookings: [
        ('a', {'queueId': 'q1', 'dayKey': '20261118', 'queuePosition': 1,
          'status': 'waiting', 'createdAt': at(6)}),
        ('b', {'queueId': 'q1', 'dayKey': '20261118', 'queuePosition': 2,
          'status': 'waiting', 'createdAt': at(7)}),
        ('c', {'queueId': 'q2', 'dayKey': '20261118', 'queuePosition': 1,
          'status': 'cancelled', 'cancelledBy': 'citizen', 'createdAt': at(6),
          'closedAt': at(8), 'slotStart': at(8, 10)}),
        ('d', {'queueId': 'q2', 'dayKey': '20261117', 'queuePosition': 4,
          'status': 'cancelled', 'cancelledBy': 'shift_ended',
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 17, 6)),
          'closedAt': at(5)}),
        ('old', {'queueId': 'q2', 'dayKey': '20261101', 'queuePosition': 1,
          'status': 'served',
          'createdAt': Timestamp.fromDate(DateTime.utc(2026, 11, 1, 6))}),
      ],
    );
    final kinds = list.map((n) => n.kind).toList();
    // Newest first.
    expect(kinds.first, WorkNoticeKind.lateCancelled);
    expect(kinds, contains(WorkNoticeKind.full));
    expect(kinds, contains(WorkNoticeKind.ended));
    expect(kinds.where((k) => k == WorkNoticeKind.booked).length, 4);
    expect(list.any((n) => n.id.contains('old')), isFalse);
  });

  test('staff see only their service', () {
    final list = WorkNotifications.build(
      now: now,
      queueId: 'q2',
      queues: {'q1': {'service': 'Bread'}, 'q2': {'service': 'Flour'}},
      bookings: [
        ('a', {'queueId': 'q1', 'status': 'waiting', 'createdAt': at(6)}),
        ('b', {'queueId': 'q2', 'status': 'absent', 'createdAt': at(6),
          'closedAt': at(9), 'queuePosition': 3}),
      ],
    );
    expect(list.map((n) => n.kind),
        [WorkNoticeKind.absent, WorkNoticeKind.booked]);
    expect(list.first.service, 'Flour');
  });
}
