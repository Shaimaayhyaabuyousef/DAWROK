import 'dart:math';
import 'booking_hours.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:shared_preferences/shared_preferences.dart';

import 'facility_time.dart';
import 'server_clock.dart';
import 'citizen_account_service.dart';
import 'credit_service.dart' show Credit;
import 'reliability_policy.dart';
import 'queue_schedule.dart';
import 'queue_policy.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class BookingReceipt {
  final String id, facilityId, facilityName, queueId, dayKey, slot;
  final String nationalId;
  final int windowNumber, queuePosition, windowCount;
  final DateTime slotStart;
  final int arrivalMinutes;

  /// The citizen already had a ticket in the first free window, so this one
  /// was moved to their next free window.
  final bool moved;
  const BookingReceipt({
    this.arrivalMinutes = 30,
    this.moved = false,
    required this.id,
    required this.facilityId,
    required this.facilityName,
    required this.queueId,
    required this.windowNumber,
    required this.queuePosition,
    required this.windowCount,
    required this.dayKey,
    required this.slot,
    required this.slotStart,
    required this.nationalId,
  });
}

/// One arrival window a citizen can still choose, with the places left in it.
typedef WindowOption = ({DateTime slot, int left});

/// Where a new ticket would go, worked out from the queue, its day counter
/// and the citizen's own tickets that day.
class SlotPlan {
  final DateTime slot;
  final String dayKey;
  final bool moved;
  final QueuePolicy policy;
  const SlotPlan(this.slot, this.dayKey, this.moved, this.policy);

  /// A small margin over the facility's notice, so a window offered on the
  /// phone is still far enough ahead when the server checks it.
  static const margin = Duration(minutes: 1);

  static String _none(int dayOffset) => dayOffset == 0
      ? 'No available booking times today.'
      : 'No available booking times on this day.';

  /// The day's windows that start at least the facility's notice from [now].
  static List<DateTime> _ahead(Map<String, dynamic> queue, DateTime now, int dayOffset) {
    final policy = QueuePolicy.of(queue);
    if (dayOffset < 0 || dayOffset > policy.bookAheadDays) {
      throw StateError('Booking that day is not available for this service.');
    }
    final closed = BookingHours.closedReason(queue, now);
    if (closed != null) throw StateError('$closed.');
    final day = dayOffset == 0 ? now : QueueSchedule.dayFrom(now, dayOffset);
    if (!policy.opensOn(QueueSchedule.weekday(day))) {
      throw StateError('This service is closed on that day.');
    }
    final start = (queue['startsAtMinutes'] as num?)?.toInt() ?? 0;
    final end = (queue['endsAtMinutes'] as num?)?.toInt() ?? 0;
    final earliest = now.add(Duration(minutes: policy.noticeMinutes)).add(margin);
    return QueueSchedule.windows(start, end, day, policy.arrivalMinutes)
        .where((t) => !t.isBefore(earliest))
        .toList();
  }

  /// Places per window for this queue on that day.
  static int perWindow(Map<String, dynamic> queue, DateTime now, int dayOffset) {
    final policy = QueuePolicy.of(queue);
    final day = dayOffset == 0 ? now : QueueSchedule.dayFrom(now, dayOffset);
    final all = QueueSchedule.windows(
      (queue['startsAtMinutes'] as num?)?.toInt() ?? 0,
      (queue['endsAtMinutes'] as num?)?.toInt() ?? 0,
      day,
      policy.arrivalMinutes,
    );
    return QueueSchedule.perWindow((queue['capacity'] as num?)?.toInt() ?? 0, all.length);
  }

  /// The windows the citizen may still choose, earliest first. An extra
  /// (reward) place is not limited per window.
  static List<WindowOption> options({
    required Map<String, dynamic> queue,
    required DateTime now,
    required int dayOffset,
    Map<String, dynamic>? daily,
    Set<String> heldSlots = const {},
    String Function(DateTime)? slotKey,
    bool extra = false,
  }) {
    final key = slotKey ?? _utcKey;
    final per = perWindow(queue, now, dayOffset);
    final used = Map<String, dynamic>.from((daily?['slots'] as Map?) ?? const {});
    return [
      for (final t in _ahead(queue, now, dayOffset))
        if (!heldSlots.contains(key(t)))
          (slot: t, left: extra ? 1 : per - ((used[key(t)] as num?)?.toInt() ?? 0)),
    ].where((o) => o.left > 0).toList();
  }

  /// Throws a [StateError] with a message for the citizen when there is no
  /// place. [daily] may be null before reading the day counter: then only the
  /// day is worked out. [wanted] is a window the citizen chose; without it
  /// the earliest free window is used.
  static SlotPlan plan({
    required Map<String, dynamic> queue,
    required DateTime now,
    required int dayOffset,
    Map<String, dynamic>? daily,
    Set<String> heldSlots = const {},
    String Function(DateTime)? slotKey,
    DateTime? wanted,
    bool extra = false,
  }) {
    final policy = QueuePolicy.of(queue);
    final ahead = _ahead(queue, now, dayOffset);
    if (ahead.isEmpty) throw StateError(_none(dayOffset));
    final dayKey = QueueSchedule.dayKey(ahead.first);
    if (daily == null) return SlotPlan(wanted ?? ahead.first, dayKey, false, policy);
    final key = slotKey ?? _utcKey;
    final free = options(
      queue: queue, now: now, dayOffset: dayOffset, daily: daily,
      slotKey: key, extra: extra,
    );
    if (wanted != null) {
      final match = free.where((o) => o.slot.isAtSameMomentAs(wanted));
      if (heldSlots.contains(key(wanted))) {
        throw StateError('You already have a ticket for this time slot.');
      }
      if (match.isEmpty) {
        throw StateError('That time is no longer available. Choose another time.');
      }
      return SlotPlan(wanted, dayKey, false, policy);
    }
    if (free.isEmpty) throw StateError(_none(dayOffset));
    // A citizen may hold several tickets in a day (different services or
    // facilities) but never two in the same arrival window: move this ticket
    // to the citizen's next free window instead, and say so.
    final mine = free.where((o) => !heldSlots.contains(key(o.slot)));
    if (mine.isEmpty) throw StateError(_none(dayOffset));
    return SlotPlan(mine.first.slot, dayKey, mine.first.slot != free.first.slot, policy);
  }

  static String _utcKey(DateTime slot) {
    final utc = slot.toUtc();
    return '${utc.hour.toString().padLeft(2, '0')}${utc.minute.toString().padLeft(2, '0')}';
  }
}

/// Assigns an arrival window and a unique daily turn in one transaction.
class BookingService {
  /// Retries after a conflict at the queue's counter, and how long to wait:
  /// a random moment that grows with each try (0.2–1.2 s, then up to 4.2 s).
  static const maxConflictRetries = 8;
  /// After this long the citizen sees the error and can try again.
  static const conflictBudget = Duration(seconds: 20);
  static Duration conflictWait(int tries, Random random) => Duration(
        milliseconds: 200 + random.nextInt(1000 * (tries < 4 ? tries : 4)),
      );
  static final _random = Random();

  BookingService._();
  static final instance = BookingService._();
  final FirebaseFirestore db = FirebaseFirestore.instance;
  String _two(int n) => n.toString().padLeft(2, '0');
  String _slotKey(DateTime slot) {
    final utc = slot.toUtc();
    return '${_two(utc.hour)}${_two(utc.minute)}';
  }

  // Listen through reconnects and app restarts without resubmitting a write.
  Stream<QueryDocumentSnapshot<Map<String, dynamic>>> recoveredTickets(
    String facilityId,
    String reward,
  ) async* {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    final prefix = 'pending-booking/$uid/$facilityId/';
    await for (final snapshot
        in db
            .collection('bookings')
            .where('citizenId', isEqualTo: uid)
            .where('status', whereIn: ['waiting', 'called'])
            .snapshots(includeMetadataChanges: true)) {
      if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites)
        continue;
      for (final doc in snapshot.docs) {
        final b = doc.data();
        if (b['facilityId'] != facilityId || b['reward'] != reward) continue;
        final base = '$prefix${b['queueId']}/$reward';
        final mine = prefs.getKeys().any(
          (k) => (k == base || k.startsWith('$base/')) && prefs.getString(k) == doc.id,
        );
        if (mine &&
            ['waiting', 'called'].contains(b['status']))
          yield doc;
      }
    }
  }

  Future<void> acknowledge(
    String fid,
    String qid,
    String reward,
    String id,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final prefs = await SharedPreferences.getInstance();
    final base = 'pending-booking/$uid/$fid/$qid/$reward';
    for (final key in prefs.getKeys().toList()) {
      if ((key == base || key.startsWith('$base/')) && prefs.getString(key) == id) {
        await prefs.remove(key);
      }
    }
  }

  /// Where a ticket would most likely go, to show before the citizen
  /// confirms. Others may book meanwhile, so the real ticket can differ.
  Future<SlotPlan> preview({
    required String facilityId,
    required String queueId,
    int dayOffset = 0,
    DateTime? slot,
  }) async {
    final found = await _lookup(facilityId, queueId, dayOffset);
    return SlotPlan.plan(
      queue: found.queue,
      now: found.now,
      dayOffset: dayOffset,
      daily: found.daily,
      heldSlots: found.held,
      slotKey: _slotKey,
      wanted: slot,
    );
  }

  /// The arrival windows the citizen can still choose on that day.
  Future<List<WindowOption>> windows({
    required String facilityId,
    required String queueId,
    int dayOffset = 0,
    bool extra = false,
  }) async {
    final found = await _lookup(facilityId, queueId, dayOffset);
    return SlotPlan.options(
      queue: found.queue,
      now: found.now,
      dayOffset: dayOffset,
      daily: found.daily,
      heldSlots: found.held,
      slotKey: _slotKey,
      extra: extra,
    );
  }

  Future<({Map<String, dynamic> queue, DateTime now, Map<String, dynamic> daily, Set<String> held})>
      _lookup(String facilityId, String queueId, int dayOffset) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sign in as a citizen to book.');
    final queueRef = db
        .collection('facilities')
        .doc(facilityId)
        .collection('queues')
        .doc(queueId);
    final q = (await queueRef.get()).data();
    if (q == null) throw StateError('This queue is not accepting tickets.');
    final now = await ServerClock.now();
    final day = SlotPlan.plan(queue: q, now: now, dayOffset: dayOffset);
    final daily = await queueRef.collection('days').doc(day.dayKey).get();
    Set<String> held = const {};
    try {
      final guard = await db
          .collection('users')
          .doc(user.uid)
          .collection('booking_days')
          .doc(day.dayKey)
          .get();
      held = ((guard.data()?['slots'] as Map?) ?? {}).keys
          .map((k) => k.toString())
          .toSet();
    } catch (_) {}
    return (queue: q, now: now, daily: daily.data() ?? const <String, dynamic>{}, held: held);
  }

  Future<BookingReceipt> reserve({
    required String facilityId,
    required String queueId,
    String reward = 'none',
    int dayOffset = 0,
    DateTime? slot,
  }) async {
    if (!['none', 'extra', 'priority'].contains(reward))
      throw ArgumentError.value(reward);
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw StateError('Sign in as a citizen to book.');
    final queueKey = '${facilityId}_${queueId}';
    final facilityRef = db.collection('facilities').doc(facilityId);
    final queueRef = facilityRef.collection('queues').doc(queueId);
    final prefs = await SharedPreferences.getInstance();
    final key = 'pending-booking/${user.uid}/$facilityId/$queueId/$reward'
        '${dayOffset == 0 ? '' : '/+$dayOffset'}';
    final pending = prefs.getString(key);
    final bookings = db.collection('bookings');
    final bookingRef = bookings.doc(pending);
    if (pending != null) {
      // A ticket that was never created cannot be read: Firestore refuses a
      // lookup of a missing document. That only means the earlier attempt
      // did not go through, so book normally (with the same id).
      QuerySnapshot<Map<String, dynamic>>? found;
      try {
        found = await bookings
            .where('citizenId', isEqualTo: user.uid)
            .where(FieldPath.documentId, isEqualTo: pending)
            .get(const GetOptions(source: Source.server));
      } on FirebaseException catch (e) {
        if (e.code != 'permission-denied') rethrow;
        debugPrint('[BOOK] earlier attempt $pending was never created; booking again');
      }
      if (found != null && found.docs.isNotEmpty) {
        final b = found.docs.single.data();
        final identity = await db.doc('citizen_identity/${user.uid}').get();
        if (!['waiting', 'called'].contains(b['status'])) {
          await prefs.remove(key);
          throw StateError('The original ticket is already closed.');
        }
        return BookingReceipt(
          id: pending,
          facilityId: facilityId,
          queueId: queueId,
          facilityName: b['facilityName'],
          nationalId: identity.data()?['nationalId'] ?? '',
          windowNumber: b['windowNumber'],
          windowCount: b['windowCount'] ?? 1,
          queuePosition: b['queuePosition'],
          dayKey: b['dayKey'],
          slot: b['slot'],
          slotStart: (b['slotStart'] as Timestamp).toDate(),
        );
      }
    }
    if (!await prefs.setString(key, bookingRef.id))
      throw StateError('Unable to save the booking request.');
    await ServerClock.now();
    final citizenRef = db.collection('users').doc(user.uid);

    late BookingReceipt receipt;
    // What the last attempt read and planned to write, printed if Firestore
    // refuses it, so a refusal can be traced to the exact rule.
    final trace = <String, Object?>{};
    DocumentReference<Map<String, dynamic>>? attemptedDaily;
    int? attemptedReserved;
    // The facility's credit as read when this booking had to take a unit.
    DocumentReference<Map<String, dynamic>>? attemptedCredit;
    int? attemptedUnits;
    // Bookings that met at the queue's counter at the same moment (a rush
    // when booking opens), refused as a conflict or by the rules seeing the
    // other booking first. None of them was saved, so each waits a random
    // moment and tries again: the rush becomes a stream.
    var conflicts = 0;
    final started = DateTime.now();
    for (;;) {
      try {
        await db.runTransaction((tx) async {
          // All reads precede writes; concurrent reservations retry atomically.
          final me = await tx.get(citizenRef);
          final identity = await tx.get(
            db.collection('citizen_identity').doc(user.uid),
          );
          final facility = await tx.get(facilityRef);
          final queue = await tx.get(queueRef);
          final now =
              ServerClock.estimate; // Recomputed on every transaction retry.
          final q = queue.data();
          if (q == null || q['archived'] == true || q['isActive'] != true) {
            throw StateError('This queue is not accepting tickets.');
          }
          final capacity = (q['capacity'] as num?)?.toInt() ?? 0;
          final day = SlotPlan.plan(queue: q, now: now, dayOffset: dayOffset);
          final dayKey = day.dayKey;
          final capacityRef = queueRef.collection('days').doc(dayKey);
          final daily = await tx.get(capacityRef);
          attemptedDaily = capacityRef;
          final reserved = (daily.data()?['reserved'] as num?)?.toInt() ?? 0;
          attemptedReserved = reserved;
          final occupied =
              reserved - ((daily.data()?['cancelled'] as num?)?.toInt() ?? 0);
          // Opening the queue's day (or its next 150 tickets) takes one unit
          // of the facility's credit, in this same transaction.
          final creditRef = db.collection('credits').doc(facilityId);
          final charge = Credit.due(reserved);
          final credit = charge ? await tx.get(creditRef) : null;
          final units = (credit?.data()?['balance'] as num?)?.toInt() ?? 0;
          attemptedCredit = charge ? creditRef : null;
          attemptedUnits = charge ? units : null;
          if ((await tx.get(queueRef.collection('closures').doc(dayKey)))
              .exists) {
            throw StateError(dayOffset == 0
                ? 'Service has been cancelled for today.'
                : 'Service has been cancelled for this day.');
          }
          final guardRef = citizenRef.collection('booking_days').doc(dayKey);
          final guard = await tx.get(guardRef);
          final heldSlots = ((guard.data()?['slots'] as Map?) ?? {}).keys
              .map((k) => k.toString()).toSet();
          final plan = SlotPlan.plan(
            queue: q, now: now, dayOffset: dayOffset,
            daily: daily.data() ?? const {}, heldSlots: heldSlots,
            slotKey: _slotKey, wanted: slot, extra: reward == 'extra',
          );
          final chosen = plan.slot;
          final usedInWindow = (((daily.data()?['slots'] as Map?) ?? const {})[_slotKey(chosen)] as num?)?.toInt() ?? 0;
          final end = (q['endsAtMinutes'] as num?)?.toInt() ?? 0;
          final slotKey = _slotKey(chosen);
          final accountRef = CitizenAccountService.instance.account(user.uid);
          final accountSnap = await tx.get(accountRef);
          final account = CitizenAccountService.policy(accountSnap.data());
          trace
            ..clear()
            ..addAll({
              'uid': user.uid,
              'role': me.data()?['role'],
              'displayName': me.data()?['displayName'],
              'facility': facilityRef.path,
              'facilityActive': facility.data()?['isActive'],
              'facilityOnline': facility.data()?['isOnline'],
              'queue': queueRef.path,
              'queueFields': {
                for (final k in ['service', 'serviceId', 'schemaVersion', 'capacity', 'rewardCapacity',
                    'windowCount', 'startsAtMinutes', 'endsAtMinutes', 'isActive', 'archived'])
                  k: q[k],
              },
              'now': now.toUtc().toIso8601String(),
              'slotUtc': chosen.toUtc().toIso8601String(),
              'slotKey': slotKey,
              'dayKey': dayKey,
              'daily': daily.data(),
              'guard': guard.data(),
              'account': accountSnap.data(),
              'reward': reward,
              'creditCharge': charge,
              'creditBalance': credit?.data()?['balance'],
              'paths': [
                citizenRef.path,
                'citizen_identity/${user.uid}',
                facilityRef.path,
                queueRef.path,
                capacityRef.path,
                queueRef.collection('closures').doc(dayKey).path,
                guardRef.path,
                accountRef.path,
                creditRef.path,
                if (q['serviceId'] is String && (q['serviceId'] as String).isNotEmpty)
                  facilityRef.collection('services').doc(q['serviceId'] as String).path,
              ],
            });
          if (account.blocked(now))
            throw StateError(
              account.reviewRequired
                  ? 'Booking is restricted pending review. Please submit a report.'
                  : 'Booking is temporarily restricted until ${account.blockedUntil!.toLocal()}.',
            );
          if (reward != 'none' && account.points < ReliabilityPolicy.rewardCost)
            throw StateError('You need 100 points to redeem this reward.');
          if (me.data()?['role'] != 'citizen') {
            throw StateError('Only citizens may reserve tickets.');
          }
          final nationalId = identity.data()?['nationalId'];
          if (nationalId is! String ||
              !RegExp(r'^\d{9}$').hasMatch(nationalId)) {
            throw StateError(
              'Complete registration with your national ID before booking.',
            );
          }
          if (facility.data()?['isActive'] != true ||
              facility.data()?['isOnline'] != true) {
            throw StateError('This facility is not currently available.');
          }
          final queues = Map<String, dynamic>.from(
            (guard.data()?['queues'] as Map?) ?? {},
          );
          final slots = Map<String, dynamic>.from(
            (guard.data()?['slots'] as Map?) ?? {},
          );
          // One ticket per service at a facility per day, whichever of its
          // queues (shifts) offers it. Older guards used the queue as key.
          // One ticket per service a day across the whole organization: a
          // citizen cannot hold the same service at two of its branches.
          final orgId = (facility.data()?['orgId'] as String?) ?? facilityId;
          final serviceKey = '$orgId|${q['service']}';
          final legacyKey = '$facilityId|${q['service']}';
          if (queues.containsKey(serviceKey) ||
              queues.containsKey(legacyKey) ||
              queues.containsKey(queueKey)) {
            throw StateError(
              orgId == facilityId
                  ? 'You already have a ticket for this service at this facility today.'
                  : 'You already have a ticket for this service at another branch today.',
            );
          }
          if (slots.containsKey(slotKey)) {
            throw StateError('You already have a ticket for this time slot.');
          }
          final rewardReserved =
              (daily.data()?['rewardReserved'] as num?)?.toInt() ?? 0;
          final rewardCapacity = (q['rewardCapacity'] as num?)?.toInt() ?? 0;
          final normalUsed = occupied - rewardReserved;
          if (reward == 'extra') {
            if (normalUsed < capacity)
              throw StateError(
                'Regular places are still available. Choose a regular booking.',
              );
            if (rewardReserved >= rewardCapacity)
              throw StateError(
                'No reward places are available for this queue.',
              );
          } else if (capacity < 1 || normalUsed >= capacity)
            throw StateError('Regular booking capacity is full.');
          DocumentSnapshot<Map<String, dynamic>>? target;
          final offers = queueRef.collection('priority_offers');
          if (reward == 'priority') {
            final options = await offers
                .where('slotStart', isEqualTo: Timestamp.fromDate(chosen))
                .get(const GetOptions(source: Source.server));
            final ordered = options.docs.toList()
              ..sort(
                (a, b) => (a.data()['position'] as int).compareTo(
                  b.data()['position'] as int,
                ),
              );
            for (final option in ordered) {
              final offer = await tx.get(option.reference);
              if (offer.exists) {
                target = offer;
                break;
              }
            }
            if (target == null)
              throw StateError(
                'No eligible waiting ticket in this arrival period. No points were charged.',
              );
          }
          // No credit left: new days stay closed; booked tickets are kept.
          if (charge && units < 1) {
            throw StateError('This facility is not taking new bookings right now.');
          }
          queues[serviceKey] = bookingRef.id;
          slots[slotKey] = bookingRef.id;
          tx.set(guardRef, {
            'uid': user.uid,
            'queues': queues,
            'slots': slots,
            'updatedAt': FieldValue.serverTimestamp(),
          });
          if (charge) {
            tx.update(creditRef, {
              'balance': units - 1,
              'chargeQueue': queueId,
              'chargeDay': dayKey,
              'chargeNo': reserved + 1,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
          tx.set(capacityRef, {
            'reserved': reserved + 1,
            'lastSlotStart': Timestamp.fromDate(chosen),
            'slots': {slotKey: usedInWindow + 1},
            'rewardReserved': rewardReserved + (reward == 'extra' ? 1 : 0),
            'lastBookingId': bookingRef.id,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          if (target != null) {
            tx.delete(target.reference);
            tx.update(bookings.doc(target.id), {
              'dispatchPosition': reserved + 1,
              'priorityBuyer': bookingRef.id,
            });
          } else if (account.streak > 0) {
            tx.set(offers.doc(bookingRef.id), {
              'slotStart': Timestamp.fromDate(chosen),
              'position': reserved + 1,
            });
          }
          tx.set(bookingRef, {
            if (target != null) 'priorityTarget': target.id,
            if (target != null) 'dispatchPosition': target.data()!['position'],
            if (account.streak > 0 && target == null) 'offersPriority': true,
            'reward': reward,
            'citizenId': user.uid,
            'citizenName': me.data()?['displayName'] ?? '',
            'facilityId': facilityId,
            'facilityName': facility.data()?['name'] ?? '',
            'queueId': queueId,
            'windowNumber': 0,
            'windowCount': (q['windowCount'] as num?)?.toInt() ?? 1,
            'routingVersion': 2,
            'arrivalMinutes': plan.policy.arrivalMinutes,
            'endsAtMinutes': end,
            'queuePosition': reserved + 1,
            'service': q['service'],
            'serviceId': q['serviceId'] ?? '',
            'dayKey': dayKey,
            'slot': slotKey,
            'slotStart': Timestamp.fromDate(chosen),
            'status': 'waiting',
            'checkedIn': false,
            'postponements': 0,
            'createdAt': FieldValue.serverTimestamp(),
          });
          if (reward != 'none') {
            tx.set(
              accountRef
                  .collection('point_transactions')
                  .doc('book_${bookingRef.id}'),
              {
                'bookingId': bookingRef.id,
                'points': -100,
                'reason': 'redeem',
                'createdAt': FieldValue.serverTimestamp(),
              },
            );
            tx.set(accountRef, {
              'points': account.points - 100,
              'streak': account.streak,
              'suspendedAt': account.suspendedAt == null
                  ? null
                  : Timestamp.fromDate(account.suspendedAt!),
              'reviewRequired': account.reviewRequired,
              'lastBookingId': bookingRef.id,
              'lastAction': 'redeem',
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
          tx.set(
            CitizenAccountService.instance
                .events(user.uid)
                .doc('book_${bookingRef.id}'),
            {
              'type': 'booking',
              'bookingId': bookingRef.id,
              'delta': reward == 'none' ? 0 : -100,
              'read': false,
              'createdAt': FieldValue.serverTimestamp(),
            },
          );
          receipt = BookingReceipt(
            id: bookingRef.id,
            facilityId: facilityId,
            facilityName: facility.data()?['name'] as String? ?? '',
            queueId: queueId,
            windowNumber: 0,
            windowCount: (q['windowCount'] as num?)?.toInt() ?? 1,
            queuePosition: reserved + 1,
            dayKey: dayKey,
            slot: slotKey,
            slotStart: chosen,
            nationalId: nationalId,
            arrivalMinutes: plan.policy.arrivalMinutes,
            moved: plan.moved,
          );
        });
        return receipt;
      } on FirebaseException catch (error) {
        final waiting = DateTime.now().difference(started);
        if (error.code == 'aborted' && conflicts < maxConflictRetries && waiting < conflictBudget) {
          conflicts++;
          await Future<void>.delayed(conflictWait(conflicts, _random));
          continue;
        }
        if ([
          'unavailable',
          'deadline-exceeded',
          'aborted',
          'unknown',
        ].contains(error.code)) {
          throw StateError(
            'Checking your booking. Reconnect and retry to retrieve the same ticket.',
          );
        }
        if (error.code == 'permission-denied') await _explainRefusal(trace);
        // Rules may observe a competing commit before the SDK's conflict check.
        // Retry only a proven counter race, never an arbitrary permission error.
        if (error.code != 'permission-denied' ||
            conflicts >= maxConflictRetries ||
            waiting >= conflictBudget ||
            attemptedDaily == null ||
            attemptedReserved == null)
          rethrow;
        final latest = await attemptedDaily!.get(
          const GetOptions(source: Source.server),
        );
        // Another booking may have taken a unit of the same credit meanwhile
        // (the first ticket of another queue of this facility).
        var creditRaced = false;
        if (attemptedCredit != null) {
          final now = await attemptedCredit!.get(const GetOptions(source: Source.server));
          creditRaced = (now.data()?['balance'] as num?)?.toInt() != attemptedUnits;
        }
        if ((latest.data()?['reserved'] as num?)?.toInt() == attemptedReserved &&
            !creditRaced)
          rethrow;
        // A proven race: wait like any other conflict, then try again.
        conflicts++;
        await Future<void>.delayed(conflictWait(conflicts, _random));
      }
    }
  }

  /// Prints what the refused booking read and planned, and which of those
  /// documents this account may read, to the debug console as [BOOK] lines.
  Future<void> _explainRefusal(Map<String, Object?> trace) async {
    debugPrint('[BOOK] refused by Firestore rules. Attempt details:');
    trace.forEach((k, v) {
      if (k != 'paths') debugPrint('[BOOK] $k = $v');
    });
    for (final path in (trace['paths'] as List?) ?? const []) {
      try {
        final snap = await db.doc(path as String).get(const GetOptions(source: Source.server));
        debugPrint('[BOOK] read ok  $path (exists: ${snap.exists})');
      } on FirebaseException catch (e) {
        debugPrint('[BOOK] read ${e.code}  $path');
      }
    }
  }
}
