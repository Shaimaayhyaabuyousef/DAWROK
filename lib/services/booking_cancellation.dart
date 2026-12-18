import 'package:flutter/foundation.dart' show debugPrint;
import 'package:cloud_firestore/cloud_firestore.dart';

import 'facility_context.dart';
import 'queue_schedule.dart';
import 'server_clock.dart';
import 'queue_policy.dart';
import 'facility_time.dart';

class BookingCancellation {
  static final db = FirebaseFirestore.instance;

  static Future<void> stopDay(String queueId) async {
    final fid = await FacilityContext.instance.requireFacilityId();
    final day = QueueSchedule.dayKey(await ServerClock.now());
    final queue = db.doc('facilities/$fid/queues/$queueId');
    final closure = queue.collection('closures').doc(day);
    await db.runTransaction((tx) async {
      if (!(await tx.get(closure)).exists) {
        tx.set(closure, {
          'closedAt': FieldValue.serverTimestamp(),
          'pending': true,
        });
      }
    });
    await finishDay(fid, queueId, day);
  }

  static Future<void> resume(String fid, String queueId) async {
    final pending = await db
        .doc('facilities/$fid/queues/$queueId')
        .collection('closures')
        .where('pending', isEqualTo: true)
        .get(const GetOptions(source: Source.server));
    for (final job in pending.docs) {
      await finishDay(fid, queueId, job.id);
    }
  }

  static Future<void> finishDay(String fid, String queueId, String day) async {
    final rows = await db
        .collection('bookings')
        .where('facilityId', isEqualTo: fid)
        .where('queueId', isEqualTo: queueId)
        .where('status', whereIn: ['waiting', 'called'])
        .get(const GetOptions(source: Source.server));
    for (final row in rows.docs) {
      final b = row.data();
      if (b['queueId'] == queueId &&
          ['waiting', 'called'].contains(b['status']) &&
          _serviceDay(b) == day) {
        await cancel(row.id, byFacility: true);
      }
    }
    await db.doc('facilities/$fid/queues/$queueId/closures/$day').update({
      'pending': false,
    });
  }

  static String _serviceDay(Map<String, dynamic> b) {
    final slot = b['slotStart'];
    return slot is Timestamp
        ? QueueSchedule.dayKey(slot.toDate())
        : b['dayKey'] as String;
  }

  /// Whether the service day of ticket [b] has ended: its day has passed,
  /// or the service's closing time on that day has.
  static bool shiftOver(Map<String, dynamic> b, DateTime now) {
    final day = b['dayKey'] as String?;
    if (day == null) return false;
    final today = QueueSchedule.dayKey(now);
    if (today.compareTo(day) > 0) return true;
    final end = (b['endsAtMinutes'] as num?)?.toInt();
    if (today != day || end == null) return false;
    final wall = FacilityTime.wall(now);
    return wall.hour * 60 + wall.minute >= end;
  }

  /// Cancelling this close to the arrival window costs commitment points.
  static bool isLate(Map<String, dynamic> b, DateTime now) {
    final slot = (b['slotStart'] as Timestamp?)?.toDate();
    return slot != null && !now.isBefore(slot.subtract(QueuePolicy.lateCancel));
  }

  /// Closes tickets whose service hours ended before they were served.
  /// Not the visitor's fault: no points are taken and paid points return.
  static Future<int> expireEnded(
    Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> tickets,
  ) async {
    final now = await ServerClock.now();
    var closed = 0;
    for (final row in tickets) {
      final b = row.data();
      if (!['waiting', 'called'].contains(b['status'])) continue;
      if (!shiftOver(b, now)) continue;
      try {
        await cancel(row.id, shiftEnded: true);
        closed++;
      } catch (e) {
        // The facility may have extended its hours; try again later.
        debugPrint('Ticket ${row.id} not closed at end of service: $e');
      }
    }
    return closed;
  }

  static Future<void> settleCitizenClosures(String uid) async {
    final tickets = await db
        .collection('bookings')
        .where('citizenId', isEqualTo: uid)
        .where('status', whereIn: ['waiting', 'called'])
        .get(const GetOptions(source: Source.server));
    for (final row in tickets.docs) {
      final b = row.data();
      if (!['waiting', 'called'].contains(b['status'])) continue;
      final closure = db.doc(
        "facilities/${b['facilityId']}/queues/${b['queueId']}/closures/${_serviceDay(b)}",
      );
      if ((await closure.get(const GetOptions(source: Source.server))).exists) {
        await cancel(row.id, byFacility: true);
      }
    }
    await expireEnded(tickets.docs);
  }

  static Future<void> cancel(
    String id, {
    bool byFacility = false,
    bool shiftEnded = false,
  }) async {
    final ticket = db.collection('bookings').doc(id);
    final now = await ServerClock.now();
    await db.runTransaction((tx) async {
      final b = (await tx.get(ticket)).data()!;
      if (b['status'] == 'cancelled') return;
      if (b['status'] != 'waiting' &&
          !((byFacility || shiftEnded) && b['status'] == 'called')) {
        throw StateError('The ticket can no longer be cancelled.');
      }
      final late = !byFacility && !shiftEnded && isLate(b, now);
      final accountRefForLate = db.doc('citizen_accounts/${b['citizenId']}');
      final accountBefore =
          late ? (await tx.get(accountRefForLate)).data() : null;
      final fid = b['facilityId'], qid = b['queueId'], uid = b['citizenId'];
      final queue = db.doc('facilities/$fid/queues/$qid');
      final daily = queue.collection('days').doc(b['dayKey'] as String);
      final guard = db.doc('users/$uid/booking_days/${b['dayKey']}');
      final account = db.doc('citizen_accounts/$uid');
      final refund =
          !late && (b['reward'] == 'extra' || b['reward'] == 'priority');
      final orgId = ((await tx.get(db.doc('facilities/$fid'))).data()?['orgId']
              as String?) ??
          fid;
      // Free the place in its arrival window, for days that count per window.
      final windowCount = ((((await tx.get(daily)).data()?['slots'] as Map?) ??
              const {})[b['slot']] as num?)
          ?.toInt();
      final stamp = FieldValue.serverTimestamp();
      if (b['status'] == 'waiting' &&
          b['offersPriority'] == true &&
          b['priorityBuyer'] == null) {
        tx.delete(queue.collection('priority_offers').doc(id));
      }
      tx.update(ticket, {
        'status': 'cancelled',
        'cancelledBy': shiftEnded
            ? 'shift_ended'
            : byFacility
            ? 'facility'
            : 'citizen',
        'closedAt': stamp,
      });
      tx.update(daily, {
        'cancelled': FieldValue.increment(1),
        'lastCancelled': id,
        'updatedAt': stamp,
        if (b['reward'] == 'extra') 'rewardReserved': FieldValue.increment(-1),
        if (windowCount != null && windowCount > 0 && b['slot'] is String)
          FieldPath(['slots', b['slot'] as String]): FieldValue.increment(-1),
      });
      tx.update(guard, {
        // The service key (current) and the queue key (tickets booked before
        // services were grouped); deleting a missing key changes nothing.
        FieldPath(['queues', '${fid}_$qid']): FieldValue.delete(),
        FieldPath(['queues', '$fid|${b['service']}']): FieldValue.delete(),
        FieldPath(['queues', '$orgId|${b['service']}']): FieldValue.delete(),
        FieldPath(['slots', b['slot'] as String]): FieldValue.delete(),
        'lastCancelled': id,
        'updatedAt': stamp,
      });
      if (b['status'] == 'called' && b['routingVersion'] == 2) {
        tx.set(queue.collection('lanes').doc('${b['windowNumber']}'), {
          'ticketId': '',
          'updatedAt': stamp,
        });
      }
      if (refund) {
        tx.update(account, {
          'points': FieldValue.increment(100),
          'lastBookingId': id,
          'lastAction': 'refund',
          'updatedAt': stamp,
        });
        tx.set(account.collection('point_transactions').doc('refund_$id'), {
          'bookingId': id,
          'points': 100,
          'reason': 'refund',
          'createdAt': stamp,
        });
      }
      if (late) {
        final before = accountBefore ?? const <String, dynamic>{};
        tx.set(account, {
          'points': ((before['points'] as num?)?.toInt() ?? 0) -
              QueuePolicy.lateCancelPoints,
          'streak': (before['streak'] as num?)?.toInt() ?? 0,
          'suspendedAt': before['suspendedAt'],
          'reviewRequired': before['reviewRequired'] == true,
          'lastBookingId': id,
          'lastAction': 'late_cancel',
          'updatedAt': stamp,
        });
        tx.set(account.collection('point_transactions').doc('late_$id'), {
          'bookingId': id,
          'points': -QueuePolicy.lateCancelPoints,
          'reason': 'late_cancel',
          'createdAt': stamp,
        });
      }
      tx.set(account.collection('events').doc('cancel_$id'), {
        'bookingId': id,
        'type': late
            ? 'late_cancelled'
            : shiftEnded
            ? 'expired'
            : byFacility
            ? 'service_cancelled'
            : 'cancelled',
        'delta': late
            ? -QueuePolicy.lateCancelPoints
            : refund
            ? 100
            : 0,
        'read': false,
        'createdAt': stamp,
      });
    });
  }
}
