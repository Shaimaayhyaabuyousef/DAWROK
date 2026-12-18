import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'credit_service.dart' show Credit;
import 'facility_time.dart';
import 'queue_schedule.dart';
import 'server_clock.dart';

/// What happened, for the facility or a staff member.
enum WorkNoticeKind {
  booked, cancelled, lateCancelled, postponed, absent, ended, full, adminCancelled,
  // The facility's credit (owner only).
  topupApproved, topupRejected, creditLow, creditEmpty,
}

class WorkNotice {
  final String id;
  final WorkNoticeKind kind;
  final DateTime at;
  final String service;

  /// Ticket number, or a count of tickets for [WorkNoticeKind.ended].
  final int? number;

  /// New number at the end of the queue for [WorkNoticeKind.postponed].
  final int? newNumber;
  final String? dayKey;

  /// Free text, such as the reason a recharge was rejected.
  final String? note;

  const WorkNotice({
    required this.id,
    required this.kind,
    required this.at,
    required this.service,
    this.number,
    this.newNumber,
    this.dayKey,
    this.note,
  });

  String get title => switch (kind) {
    WorkNoticeKind.booked => 'New booking',
    WorkNoticeKind.cancelled => 'Booking cancelled',
    WorkNoticeKind.lateCancelled => 'Late cancellation',
    WorkNoticeKind.postponed => 'Ticket postponed',
    WorkNoticeKind.absent => 'Visitor absent',
    WorkNoticeKind.ended => 'Service hours ended',
    WorkNoticeKind.full => 'Queue fully booked',
    WorkNoticeKind.adminCancelled => 'Booking cancelled by DAWROK',
    WorkNoticeKind.topupApproved => 'Credit added',
    WorkNoticeKind.topupRejected => 'Recharge request rejected',
    WorkNoticeKind.creditLow => 'Credit is running low',
    WorkNoticeKind.creditEmpty => 'Credit has run out',
  };

  String get body => switch (kind) {
    WorkNoticeKind.booked => 'Ticket $number booked in $service',
    WorkNoticeKind.cancelled => 'The visitor cancelled ticket $number in $service',
    WorkNoticeKind.lateCancelled =>
      'Ticket $number in $service was cancelled less than 15 minutes before arrival',
    WorkNoticeKind.postponed =>
      'Ticket $number in $service moved to the end as number $newNumber',
    WorkNoticeKind.absent => 'Ticket $number in $service did not arrive in time',
    WorkNoticeKind.ended => '$number tickets in $service closed without penalty',
    WorkNoticeKind.full => '$service has no places left for ${_day(dayKey)}',
    WorkNoticeKind.adminCancelled => 'Ticket $number in $service was cancelled by the DAWROK administration',
    WorkNoticeKind.topupApproved => '$number units were added to your credit',
    WorkNoticeKind.topupRejected => 'Reason: ${note ?? ''}',
    WorkNoticeKind.creditLow => '$number units left. Recharge before new bookings stop.',
    WorkNoticeKind.creditEmpty =>
      'New bookings are paused until you recharge. Booked tickets are served as usual.',
  };

  static String _day(String? key) {
    if (key == null || key.length != 8) return 'this day';
    final today = QueueSchedule.dayKey(ServerClock.estimate);
    if (key == today) return 'today';
    return '${int.parse(key.substring(6))}/${int.parse(key.substring(4, 6))}';
  }
}

/// Builds the notification list of a facility (all services) or of a staff
/// member (their service) from the tickets they can already see. Nothing
/// extra is written to the database; "seen" is kept on this phone.
class WorkNotifications {
  WorkNotifications._();

  static const _window = Duration(days: 3);
  static const _limit = 80;

  /// [owner]: the facility's own account, which also hears about its credit.
  static Stream<List<WorkNotice>> watch(String facilityId,
      {String? queueId, bool owner = false}) {
    final db = FirebaseFirestore.instance;
    final queues = db
        .collection('facilities')
        .doc(facilityId)
        .collection('queues')
        .snapshots();
    // Notices cover the last three days; a day more covers tickets closed late.
    final bookings = db
        .collection('bookings')
        .where('facilityId', isEqualTo: facilityId)
        .where('dayKey', isGreaterThanOrEqualTo:
            QueueSchedule.since(ServerClock.estimate, _window.inDays + 1))
        .snapshots();
    late StreamController<List<WorkNotice>> out;
    QuerySnapshot<Map<String, dynamic>>? q, b;
    // Credit is extra: if it cannot be read, the rest still shows.
    Map<String, dynamic>? credit;
    var topups = <(String, Map<String, dynamic>)>[];
    final subs = <StreamSubscription<Object?>>[];
    void emit() {
      if (q == null || b == null) return;
      out.add(build(
        queues: {for (final d in q!.docs) d.id: d.data()},
        bookings: [for (final d in b!.docs) (d.id, d.data())],
        now: ServerClock.estimate,
        queueId: queueId,
        credit: credit,
        topups: topups,
      ));
    }

    out = StreamController<List<WorkNotice>>(
      onListen: () {
        subs.add(queues.listen((s) {
          q = s;
          emit();
        }, onError: out.addError));
        subs.add(bookings.listen((s) {
          b = s;
          emit();
        }, onError: out.addError));
        if (owner) {
          subs.add(db.collection('credits').doc(facilityId).snapshots().listen((s) {
            credit = s.data() ?? const {'balance': 0};
            emit();
          }, onError: (_) {}));
          subs.add(db
              .collection('credit_requests')
              .where('facilityId', isEqualTo: facilityId)
              .snapshots()
              .listen((s) {
            topups = [for (final d in s.docs) (d.id, d.data())];
            emit();
          }, onError: (_) {}));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  /// Pure, so it can be tested without Firebase.
  @visibleForTesting
  static List<WorkNotice> build({
    required Map<String, Map<String, dynamic>> queues,
    required List<(String, Map<String, dynamic>)> bookings,
    required DateTime now,
    String? queueId,
    Map<String, dynamic>? credit,
    List<(String, Map<String, dynamic>)> topups = const [],
  }) {
    final since = now.subtract(_window);
    final out = <WorkNotice>[];
    DateTime? time(Object? v) => v is Timestamp ? v.toDate() : null;
    bool recent(DateTime? t) => t != null && t.isAfter(since);
    String name(String qid) =>
        (queues[qid]?['service'] as String?)?.trim().isNotEmpty == true
        ? queues[qid]!['service'] as String
        : 'Queue';
    final ended = <String, ({int count, DateTime at, String qid})>{};
    final active = <String, List<DateTime>>{};

    for (final (id, m) in bookings) {
      final qid = m['queueId'] as String? ?? '';
      if (queueId != null && qid != queueId) continue;
      final number = (m['queuePosition'] as num?)?.toInt();
      final service = name(qid);
      final created = time(m['createdAt']);
      final closed = time(m['closedAt']);
      final status = m['status'] as String? ?? '';
      if (recent(created)) {
        out.add(WorkNotice(id: 'b_$id', kind: WorkNoticeKind.booked,
            at: created!, service: service, number: number));
      }
      final day = m['dayKey'] as String?;
      if (status != 'cancelled' && created != null && day != null) {
        (active['$qid/$day'] ??= []).add(created);
      }
      final postponed = time(m['postponedAt']);
      if (recent(postponed) && m['postponedTo'] != null) {
        out.add(WorkNotice(id: 'p_$id', kind: WorkNoticeKind.postponed,
            at: postponed!, service: service, number: number,
            newNumber: (m['postponedTo'] as num).toInt()));
      }
      if (!recent(closed)) continue;
      if (status == 'absent') {
        out.add(WorkNotice(id: 'a_$id', kind: WorkNoticeKind.absent,
            at: closed!, service: service, number: number));
      } else if (status == 'cancelled') {
        final by = m['cancelledBy'];
        if (by == 'shift_ended') {
          final key = '$qid/$day';
          final old = ended[key];
          ended[key] = (
            count: (old?.count ?? 0) + 1,
            at: old == null || closed!.isAfter(old.at) ? closed! : old.at,
            qid: qid,
          );
        } else if (by == 'admin') {
          out.add(WorkNotice(id: 'x_$id', kind: WorkNoticeKind.adminCancelled,
              at: closed!, service: service, number: number));
        } else if (by == 'citizen') {
          final slot = time(m['slotStart']);
          final late = slot != null &&
              !closed!.isBefore(slot.subtract(const Duration(minutes: 15)));
          out.add(WorkNotice(id: 'c_$id',
              kind: late ? WorkNoticeKind.lateCancelled : WorkNoticeKind.cancelled,
              at: closed!, service: service, number: number));
        }
      }
    }
    ended.forEach((key, e) => out.add(WorkNotice(id: 'e_$key',
        kind: WorkNoticeKind.ended, at: e.at, service: name(e.qid),
        number: e.count)));
    active.forEach((key, times) {
      final qid = key.split('/').first;
      final capacity = (queues[qid]?['capacity'] as num?)?.toInt() ?? 0;
      if (capacity < 1 || times.length < capacity) return;
      times.sort();
      final at = times[capacity - 1];
      if (!recent(at)) return;
      out.add(WorkNotice(id: 'f_$key', kind: WorkNoticeKind.full, at: at,
          service: name(qid), dayKey: key.split('/').last));
    });
    if (queueId == null) {
      for (final (id, m) in topups) {
        final decided = time(m['decidedAt']);
        if (!recent(decided)) continue;
        if (m['status'] == 'approved') {
          out.add(WorkNotice(id: 't_$id', kind: WorkNoticeKind.topupApproved,
              at: decided!, service: '', number: (m['units'] as num?)?.toInt()));
        } else if (m['status'] == 'rejected') {
          out.add(WorkNotice(id: 'r_$id', kind: WorkNoticeKind.topupRejected,
              at: decided!, service: '', note: m['reason'] as String? ?? ''));
        }
      }
      if (credit != null) {
        // A state, not an event: shown for as long as it lasts.
        final balance = (credit['balance'] as num?)?.toInt() ?? 0;
        final open = queues.values
            .where((q) => q['isActive'] == true && q['archived'] != true)
            .length;
        final at = time(credit['updatedAt']) ?? now;
        if (balance < 1) {
          out.add(WorkNotice(id: 'z_credit', kind: WorkNoticeKind.creditEmpty,
              at: at, service: ''));
        } else if (balance <= Credit.lowAt(open)) {
          out.add(WorkNotice(id: 'l_credit_$balance', kind: WorkNoticeKind.creditLow,
              at: at, service: '', number: balance));
        }
      }
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out.length > _limit ? out.sublist(0, _limit) : out;
  }

  static String _seenKey() =>
      'work_notices_seen/${FirebaseAuth.instance.currentUser?.uid ?? ''}';

  /// When this person last opened their notifications on this phone.
  static final seen = ValueNotifier<DateTime?>(null);

  static Future<void> loadSeen() async {
    final prefs = await SharedPreferences.getInstance();
    final ms = prefs.getInt(_seenKey());
    seen.value = ms == null
        ? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)
        : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }

  static Future<void> markSeen(DateTime at) async {
    seen.value = at;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_seenKey(), at.millisecondsSinceEpoch);
  }

  /// The day's date in the facility, for grouping.
  static DateTime facilityDay(DateTime t) {
    final w = FacilityTime.wall(t);
    return DateTime.utc(w.year, w.month, w.day);
  }
}
