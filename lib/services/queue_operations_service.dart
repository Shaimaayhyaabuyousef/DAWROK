import 'work_hours.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import 'server_clock.dart';
import 'queue_schedule.dart';
import 'booking_order.dart';
import 'queue_audit_service.dart';
import 'citizen_account_service.dart';
import 'queue_assignment_service.dart';

/// Owner and assigned employee share the same transactional operations.
class QueueOperationsService {
  QueueOperationsService._();
  static final instance = QueueOperationsService._();
  final db = FirebaseFirestore.instance;

  /// The window calls and checks in tickets only during the facility's
  /// working hours; booking hours play no part here.
  Future<void> _openNow(String fid) async {
    final f = (await db.collection('facilities').doc(fid).get()).data();
    final closed = WorkHours.windowClosed(f, ServerClock.estimate);
    if (closed != null) throw StateError(closed);
  }

  Future<void> _log(String fid, String label, String id) async {
    try {
      await QueueAuditService.record(fid, label, id);
    } catch (e) {
      debugPrint('Queue action saved; log unavailable: $e');
    }
  }

  /// Publishes the called position so waiting citizens can see how many
  /// people are ahead of them. Best effort: the call itself already succeeded.
  Future<void> _publishProgress(
    DocumentReference<Map<String, dynamic>> qref,
    QueryDocumentSnapshot<Map<String, dynamic>> ticket,
  ) async {
    final position = ((ticket.data()['postponedTo'] ??
            ticket.data()['queuePosition']) as num?)
        ?.toInt();
    final day = ticket.data()['dayKey'];
    if (position == null || day is! String) return;
    try {
      final ref = qref.collection('progress').doc(day);
      // Time between calls in this queue, smoothed, so waiting citizens can
      // see when the queue runs late.
      int? average;
      try {
        final before = (await ref.get()).data();
        final last = (before?['updatedAt'] as Timestamp?)?.toDate();
        final old = (before?['avgServiceSeconds'] as num?)?.toInt();
        if (last != null) {
          final gap = ServerClock.estimate.difference(last).inSeconds;
          if (gap > 0 && gap <= 2 * 3600) {
            average = old == null ? gap : (old * 0.7 + gap * 0.3).round();
          } else {
            average = old;
          }
        }
      } catch (_) {}
      await ref.set({
        'position': position,
        'ticketId': ticket.id,
        if (average != null) 'avgServiceSeconds': average.clamp(0, 7200),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Queue progress not published: $e');
    }
  }

  /// The id of the ticket a free counter should call: the first whose arrival window
  /// has started, in queue order. When none is due, the counter does not sit
  /// idle: it calls the first citizen who has said they are already at the
  /// facility, even though their window has not started.
  static String? nextTicket(
    Map<String, Map<String, dynamic>> tickets,
    DateTime now, {
    Set<String> cancelled = const {},
  }) {
    final waiting = tickets.entries.where((e) => e.value['status'] == 'waiting').toList()
      ..sort((a, b) => compareBookingRows(a.value, a.key, b.value, b.key, cancelled: cancelled));
    bool due(Map<String, dynamic> t) =>
        !((t['slotStart'] as Timestamp?)?.toDate().isAfter(now) ?? false);
    for (final e in waiting) {
      if (due(e.value)) return e.key;
    }
    for (final e in waiting) {
      if (e.value['arrivedAt'] != null) return e.key;
    }
    return null;
  }

  Future<String> callNext(
    String fid,
    String qid,
    int window, {
    bool owner = false,
  }) async {
    await ServerClock.now();
    await _openNow(fid);
    // Refetch after a conflict: another window may have taken the candidate.
    for (var attempt = 0; attempt < 4; attempt++) {
      // This queue's tickets from yesterday on: enough to order today's
      // waiting tickets and their swaps, without reading the whole history.
      final snap = await db
          .collection('bookings')
          .where('facilityId', isEqualTo: fid)
          .where('queueId', isEqualTo: qid)
          .where('dayKey', isGreaterThanOrEqualTo: QueueSchedule.since(ServerClock.estimate, 1))
          .get();
      final cancelled = cancelledTicketIds(snap.docs);
      final mine = {
        for (final d in snap.docs)
          if (d.data()['queueId'] == qid) d.id: d,
      };
      final next = nextTicket(
        {for (final e in mine.entries) e.key: e.value.data()},
        ServerClock.estimate,
        cancelled: cancelled,
      );
      if (next == null) return 'No tickets are due for service yet.';
      final candidate = mine[next]!;
      final qref = db
          .collection('facilities')
          .doc(fid)
          .collection('queues')
          .doc(qid);
      final lane = qref.collection('lanes').doc('$window');
      try {
        await db.runTransaction((tx) async {
          if (owner) await checkOwnerWindow(tx, fid, qid, window);
          final q = (await tx.get(qref)).data();
          final lock = (await tx.get(lane)).data();
          final ticket = (await tx.get(candidate.reference)).data();
          if (q == null ||
              q['archived'] == true ||
              !serviceWindows((q['windowCount'] as num?)?.toInt() ?? 1)
                  .contains(window)) {
            throw StateError('This service position is unavailable.');
          }
          if ((lock?['ticketId'] as String? ?? '').isNotEmpty) {
            throw StateError('Finish or postpone the current ticket first.');
          }
          if (ticket?['status'] != 'waiting') throw const QueueClaimConflict();
          final time = (ticket?['slotStart'] as Timestamp?)?.toDate();
          if (time != null &&
              time.isAfter(ServerClock.estimate) &&
              ticket?['arrivedAt'] == null) {
            throw StateError(
              'The next ticket is scheduled for ${time.toLocal()}.',
            );
          }
          if (ticket?['offersPriority'] == true &&
              ticket?['priorityBuyer'] == null) {
            tx.delete(qref.collection('priority_offers').doc(candidate.id));
          }
          tx.update(candidate.reference, {
            'status': 'called',
            'windowNumber': window,
            'routingVersion': 2,
            'calledAt': FieldValue.serverTimestamp(),
          });
          tx.set(lane, {
            'ticketId': candidate.id,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        });
        await _log(fid, 'Called', candidate.id);
        await _publishProgress(qref, candidate);
        return 'Calling ticket #${candidate.id}';
      } on QueueClaimConflict {
        continue;
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied' || attempt == 3) rethrow;
        final fresh = await candidate.reference.get(
          const GetOptions(source: Source.server),
        );
        if (fresh.data()?['status'] == 'waiting') rethrow;
      }
    }
    throw StateError('The queue changed. Please tap Next again.');
  }

  Future<Map<String, dynamic>> checkIn(
    String id,
    String fid,
    String qid,
    int window, {
    bool owner = false,
  }) async {
    await ServerClock.now();
    await _openNow(fid);
    final ref = db.collection('bookings').doc(id);
    return db.runTransaction((tx) async {
      if (owner) await checkOwnerWindow(tx, fid, qid, window);
      final b = (await tx.get(ref)).data();
      if (b == null || b['facilityId'] != fid || b['queueId'] != qid) {
        throw StateError('Ticket does not belong to this queue.');
      }
      if (b['status'] != 'called' || b['windowNumber'] != window) {
        throw StateError(
          'This ticket is not the current turn at this counter.',
        );
      }
      if (b['routingVersion'] == 2) {
        final lane = db
            .collection('facilities')
            .doc(fid)
            .collection('queues')
            .doc(qid)
            .collection('lanes')
            .doc('$window');
        if ((await tx.get(lane)).data()?['ticketId'] != id) {
          throw StateError('The current ticket changed.');
        }
      }
      if (b['checkedIn'] == true) {
        throw StateError('Ticket already checked in.');
      }
      tx.update(ref, {'checkedIn': true});
      return b;
    });
  }

  Future<void> postpone(
    String id,
    String fid,
    String qid,
    int window, {
    bool owner = false,
  }) async {
    final ref = db.collection('bookings').doc(id);
    final lane = db
        .collection('facilities')
        .doc(fid)
        .collection('queues')
        .doc(qid)
        .collection('lanes')
        .doc('$window');
    // The postponed ticket goes after the last ticket of its day.
    final current = (await ref.get(const GetOptions(source: Source.server)))
        .data();
    var last = 0;
    final rows = await db
        .collection('bookings')
        .where('facilityId', isEqualTo: fid)
        .where('queueId', isEqualTo: qid)
        .where('dayKey', isEqualTo: current?['dayKey'] ?? '')
        .get(const GetOptions(source: Source.server));
    for (final d in rows.docs) {
      final m = d.data();
      for (final k in ['queuePosition', 'postponedTo']) {
        final v = (m[k] as num?)?.toInt() ?? 0;
        if (v > last) last = v;
      }
    }
    await db.runTransaction((tx) async {
      if (owner) await checkOwnerWindow(tx, fid, qid, window);
      final b = (await tx.get(ref)).data();
      final lock = (await tx.get(lane)).data();
      if (b == null ||
          b['facilityId'] != fid ||
          b['queueId'] != qid ||
          b['status'] != 'called' ||
          (b['routingVersion'] == 2 &&
              (b['windowNumber'] != window || lock?['ticketId'] != id))) {
        throw StateError('The current ticket changed.');
      }
      tx.update(ref, {
        'status': 'waiting',
        'postponements': (b['postponements'] as num).toInt() + 1,
        'postponedAt': FieldValue.serverTimestamp(),
        'postponedTo': last + 1,
        'windowNumber': 0,
      });
      if (b['routingVersion'] == 2) {
        tx.set(lane, {
          'ticketId': '',
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });
    await _log(fid, 'Postponed', id);
  }

  Future<void> close(
    String id,
    String fid,
    String outcome, {
    bool owner = false,
    String? queueId,
    int? window,
  }) async {
    await CitizenAccountService.instance.completeTicket(
      id,
      fid,
      outcome,
      owner: owner,
      queueId: queueId,
      window: window,
    );
    await _log(fid, outcome, id);
  }
}

class QueueClaimConflict implements Exception {
  const QueueClaimConflict();
}
