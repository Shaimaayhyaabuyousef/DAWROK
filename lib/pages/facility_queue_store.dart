import '../services/facility_time.dart';
import '../services/booking_hours.dart';
import 'dart:async';
import '../services/queue_floors.dart';
import '../services/work_hours.dart';
import '../services/queue_assignment_service.dart';
import '../services/queue_catalog.dart';
import '../services/queue_policy.dart';
import '../services/service_info.dart';
import '../services/booking_cancellation.dart';
import '../services/server_clock.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../services/facility_context.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Firestore queue configuration, independent of service-window assignments.
enum FacilityQueueShift { morning, evening }

class FacilityQueue {
  final String? documentId;
  final int windowNumber; // Stable legacy queue number, not a service window.
  final int windowCount;
  final String service;
  final String counter;
  final int capacity;
  final int rewardCapacity;
  final int beneficiaries;
  final int waitingMinutes;
  final FacilityQueueShift shift;
  final TimeOfDay startsAt;
  final TimeOfDay endsAt;
  final bool isActive;

  /// Stopped by the DAWROK administrator: the facility cannot run it.
  final bool adminStop;
  final QueuePolicy policy;

  /// The branch floor the service is on ('' when the branch has no floors).
  final String floor;

  /// When citizens may book in this queue; null on older queues.
  final BookingHours? bookingHours;

  /// What the service is, in the facility's words ('' when not written).
  final String about;

  /// What a citizen should bring ('' when not written).
  final String bring;

  const FacilityQueue({
    this.about = '',
    this.bring = '',
    this.bookingHours,
    this.floor = '',
    this.policy = const QueuePolicy(),
    this.documentId,
    required this.windowNumber,
    this.windowCount = 1,
    required this.service,
    required this.counter,
    required this.capacity,
    this.rewardCapacity = 0,
    required this.beneficiaries,
    required this.waitingMinutes,
    required this.shift,
    required this.startsAt,
    required this.endsAt,
    required this.isActive,
    this.adminStop = false,
  });

  FacilityQueue copyWith({
    String? service,
    String? counter,
    int? capacity,
    int? rewardCapacity,
    int? beneficiaries,
    int? waitingMinutes,
    FacilityQueueShift? shift,
    TimeOfDay? startsAt,
    TimeOfDay? endsAt,
    bool? isActive,
  }) {
    return FacilityQueue(
      about: about,
      bring: bring,
      bookingHours: bookingHours,
      floor: floor,
      policy: policy,
      documentId: documentId,
      windowNumber: windowNumber,
      windowCount: windowCount,
      service: service ?? this.service,
      counter: counter ?? this.counter,
      capacity: capacity ?? this.capacity,
      rewardCapacity: rewardCapacity ?? this.rewardCapacity,
      beneficiaries: beneficiaries ?? this.beneficiaries,
      waitingMinutes: waitingMinutes ?? this.waitingMinutes,
      shift: shift ?? this.shift,
      startsAt: startsAt ?? this.startsAt,
      endsAt: endsAt ?? this.endsAt,
      isActive: isActive ?? this.isActive,
      adminStop: adminStop,
    );
  }
}

class FacilityQueueDraft {
  final int windowCount;
  final String service;
  final int capacity;
  final int rewardCapacity;
  final int waitingMinutes;
  final FacilityQueueShift shift;
  final TimeOfDay startsAt;
  final TimeOfDay endsAt;
  final QueuePolicy policy;
  final String floor;
  final BookingHours? bookingHours;
  final String about;
  final String bring;

  const FacilityQueueDraft({
    this.about = '',
    this.bring = '',
    this.bookingHours,
    this.floor = '',
    this.policy = const QueuePolicy(),
    this.windowCount = 0,
    required this.service,
    required this.capacity,
    this.rewardCapacity = 0,
    required this.waitingMinutes,
    required this.shift,
    required this.startsAt,
    required this.endsAt,
  });
}

String facilityTimeText(TimeOfDay time) {
  final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
  final minute = time.minute.toString().padLeft(2, '0');
  return '${hour.toString().padLeft(2, '0')}:$minute ${time.period == DayPeriod.am ? 'AM' : 'PM'}';
}

int facilityTimeInMinutes(TimeOfDay time) => time.hour * 60 + time.minute;

class FacilityQueueStore extends ChangeNotifier {
  FacilityQueueStore._() {
    _authSub = FirebaseAuth.instance.authStateChanges().listen((_) {
      _watch?.cancel();
      _bookingsSub?.cancel();
      _facilitySub?.cancel();
      _floors = const [];
      _work = null;
      _counts = {};
      _facilityId = null;
      _queues.clear();
      hasLoadedQueues = false;
      error = null;
      notifyListeners();
      _listen();
    });
  }
  static final instance = FacilityQueueStore._();
  final _db = FirebaseFirestore.instance;
  StreamSubscription<User?>? _authSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _watch, _bookingsSub;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _facilitySub;
  List<String> _floors = const [];

  /// The branch's floors, in the order the manager set.
  List<String> get floors => _floors;

  WorkHours? _work;

  /// The facility's working hours, or null until the manager sets them.
  WorkHours? get work => _work;
  Map<int,int> _counts = {};
  final Set<String> _expiryTried = {};
  String? _facilityId;
  String? error;
  bool hasLoadedQueues = false;
  final List<FacilityQueue> _queues = [];

  List<FacilityQueue> get queues => List.unmodifiable(_queues);
  int get totalQueues => _queues.length;
  int get totalWaiting => _queues.fold(0, (n, q) => n + q.beneficiaries);
  int get averageWaitMinutes => _queues.isEmpty ? 0 :
    (_queues.fold<int>(0, (n, q) => n + q.waitingMinutes) / _queues.length).round();

  Future<void> _listen() async {
    try {
      final id = await FacilityContext.instance.requireFacilityId();
      _facilityId = id;
      await _facilitySub?.cancel();
      _facilitySub = _db.collection('facilities').doc(id).snapshots().listen((s) {
        _floors = cleanFloors(s.data()?['floors'] as List? ?? const []);
        _work = WorkHours.of(s.data());
        notifyListeners();
      }, onError: (Object _) {});
      _bookingsSub = _db.collection('bookings')
          .where('facilityId', isEqualTo: id)
          .where('status', whereIn: ['waiting', 'called']).snapshots().listen((snap) {
        // Tickets left when service hours end close without points lost.
        final now = ServerClock.estimate;
        final ended = snap.docs.where((d) =>
            ['waiting', 'called'].contains(d.data()['status']) &&
            BookingCancellation.shiftOver(d.data(), now) &&
            _expiryTried.add(d.id)).toList();
        if (ended.isNotEmpty) BookingCancellation.expireEnded(ended);
        final counts = <int,int>{};
        for (final doc in snap.docs) {
          final data = doc.data();
          if (data['status'] != 'waiting' && data['status'] != 'called') continue;
          final window = int.tryParse((data['queueId'] as String? ?? '').replaceFirst('window_', '')) ?? 0;
          counts[window] = (counts[window] ?? 0) + 1;
        }
        _counts = counts;
        for (var i = 0; i < _queues.length; i++) {
          final q = _queues[i];
          _queues[i] = q.copyWith(beneficiaries: counts[q.windowNumber] ?? 0);
        }
        notifyListeners();
      }, onError: (Object e) { error = e.toString(); notifyListeners(); });
      _watch = _db.collection('facilities').doc(id).collection('queues')
          .snapshots().listen((snap) {
        _queues
          ..clear()
          ..addAll(snap.docs.where((d) => d.data()['archived'] != true)
              .map(_fromDoc).map((q) => q.copyWith(beneficiaries: _counts[q.windowNumber] ?? 0)));
        hasLoadedQueues = true;
        _queues.sort((a,b) => a.windowNumber.compareTo(b.windowNumber));
        error = null;
        notifyListeners();
      }, onError: (Object e) { error = 'Failed to load queues: $e'; debugPrint('DAWROK $error'); notifyListeners(); });
    } catch (e) {
      error = 'Failed to load facility: $e'; debugPrint('DAWROK $error');
      _queues.clear();
      notifyListeners();
    }
  }

  // Fetch a fresh server snapshot even if the real-time listener was lost.
  Future<void> refresh() async {
    try {
      final id = await FacilityContext.instance.requireFacilityId();
      if (_facilityId != id || _watch == null) {
        await _watch?.cancel();
        await _bookingsSub?.cancel();
        _watch = null;
        _bookingsSub = null;
        await _listen();
      }
      final snapshot = await _db.collection('facilities').doc(id)
          .collection('queues').get(const GetOptions(source: Source.server));
      _facilityId = id;
      _queues
        ..clear()
        ..addAll(snapshot.docs.where((d) => d.data()['archived'] != true)
          .map(_fromDoc).map((q) =>
            q.copyWith(beneficiaries: _counts[q.windowNumber] ?? 0)));
      hasLoadedQueues = true;
      _queues.sort((a, b) => a.windowNumber.compareTo(b.windowNumber));
      error = null;
      notifyListeners();
      debugPrint('DAWROK: loaded ${snapshot.docs.length} queue documents '
          'from facilities/$id/queues');
    } catch (e) {
      error = 'Could not refresh facility queues: $e';
      debugPrint('DAWROK $error');
      notifyListeners();
      rethrow;
    }
  }

  FacilityQueue _fromDoc(QueryDocumentSnapshot<Map<String,dynamic>> doc) {
    final m = doc.data();
    final start = (m['startsAtMinutes'] as num?)?.toInt() ?? 480;
    final end = (m['endsAtMinutes'] as num?)?.toInt() ?? 1020;
    return FacilityQueue(
      about: ServiceInfo.text(m['about'], ServiceInfo.aboutMax),
      bring: ServiceInfo.text(m['bring'], ServiceInfo.bringMax),
      bookingHours: BookingHours.of(m),
      floor: (m['floor'] as String?) ?? '',
      policy: QueuePolicy.of(m),
      documentId: doc.id,
      windowNumber: (m['windowNumber'] as num?)?.toInt() ?? 0,
      windowCount: (m['windowCount'] as num?)?.toInt() ?? 1,
      service: m['service'] as String? ?? '',
      counter: m['counter'] as String? ?? 'A',
      capacity: (m['capacity'] as num?)?.toInt() ?? 0,
      rewardCapacity: (m['rewardCapacity'] as num?)?.toInt() ?? 0,
      beneficiaries: (m['waitingCount'] as num?)?.toInt() ?? 0,
      waitingMinutes: (m['waitingMinutes'] as num?)?.toInt() ?? 0,
      shift: m['shift'] == 'evening' ? FacilityQueueShift.evening : FacilityQueueShift.morning,
      startsAt: TimeOfDay(hour: start ~/ 60, minute: start % 60),
      endsAt: TimeOfDay(hour: end ~/ 60, minute: end % 60),
      isActive: m['isActive'] == true,
      adminStop: m['adminStop'] == true,
    );
  }

  DocumentReference<Map<String,dynamic>> _ref(int n) {
    final id = _facilityId;
    if (id == null) throw StateError('Facility data has not loaded.');
    return _db.collection('facilities').doc(id).collection('queues').doc('window_$n');
  }

  Future<void> create(FacilityQueueDraft draft) async {
    final id = await FacilityContext.instance.requireFacilityId();
    final fac = _db.collection('facilities').doc(id);
    late DocumentReference<Map<String, dynamic>> createdQueue;
    await _db.runTransaction((tx) async {
      final snap = await tx.get(fac);
      final n = ((snap.data()?['nextWindowNumber'] as num?)?.toInt() ?? 0) + 1;
      final catalog = await QueueCatalog.prepare(tx, fac, 'window_$n', draft.service, draft.windowCount, 0);
      catalog.write(tx);
      tx.update(fac, {'nextWindowNumber': n});
      createdQueue = fac.collection('queues').doc('window_$n');
      tx.set(createdQueue, {
        'windowNumber': n,
        'windowCount': draft.windowCount,
        'service': catalog.name,
        'serviceId': catalog.serviceId, 'schemaVersion': 3,
        'counter': 'A',
        'capacity': draft.capacity,
    'rewardCapacity': draft.rewardCapacity,
        'waitingCount': 0,
        'waitingMinutes': draft.waitingMinutes,
        'shift': draft.shift.name,
        'startsAtMinutes': facilityTimeInMinutes(draft.startsAt),
        'endsAtMinutes': facilityTimeInMinutes(draft.endsAt),
        'isActive': false,
        'archived': false,
        'floor': draft.floor,
        ...ServiceInfo.fields(draft.about, draft.bring),
        ...?draft.bookingHours?.toFields(),
        ...draft.policy.toFields(),
        'createdAt': FieldValue.serverTimestamp(),
      });
    });

    await QueueAssignmentService.instance.rebalance(id);
    // Check the actual server document, not only local UI state.
    final verified = await createdQueue.get(
      const GetOptions(source: Source.server),
    );
    if (!verified.exists) {
      throw StateError(
        'Firestore committed but could not find ${createdQueue.path}.',
      );
    }
    debugPrint('DAWROK: created queue at ${createdQueue.path}');
    try {
      await refresh();
    } catch (e) {
      // The queue is already persisted; this is a read/sync failure.
      error = 'Queue saved at ${createdQueue.path}, but list refresh failed: $e';
      debugPrint('DAWROK $error');
      notifyListeners();
    }
  }

  Future<void> update(int n, FacilityQueueDraft draft) async {
    final ref = _ref(n);
    final before = await ref.get();
    if ((before.data()?['windowCount'] ?? 1) != draft.windowCount) {
      final tickets = await _db.collection('bookings').where('facilityId', isEqualTo: _facilityId)
          .where('queueId', isEqualTo: ref.id).where('status', isEqualTo: 'called').limit(1).get();
      if (tickets.docs.isNotEmpty) {
        throw StateError('Finish called tickets before changing the number of windows.');
      }
    }
    await _db.runTransaction((tx) async {
      final q = (await tx.get(ref)).data()!;
      final oldCount = (q['windowCount'] as num?)?.toInt() ?? 1;
      if (oldCount != draft.windowCount) {
        for (final w in serviceWindows(oldCount)) {
          final lane = await tx.get(ref.collection('lanes').doc('$w'));
          if ((lane.data()?['ticketId'] as String? ?? '').isNotEmpty) {
            throw StateError('Finish called tickets before changing windows.');
          }
        }
      }
      final catalog = await QueueCatalog.prepare(tx, ref.parent.parent!, ref.id, draft.service, draft.windowCount, oldCount);
      catalog.write(tx);
      tx.update(ref, {
        'service': catalog.name, 'serviceId': catalog.serviceId, 'schemaVersion': 3, 'windowCount': draft.windowCount,
        'capacity': draft.capacity, 'rewardCapacity': draft.rewardCapacity,
        'waitingMinutes': draft.waitingMinutes, 'shift': draft.shift.name,
        'startsAtMinutes': facilityTimeInMinutes(draft.startsAt),
        'endsAtMinutes': facilityTimeInMinutes(draft.endsAt),
        'floor': draft.floor,
        ...ServiceInfo.fields(draft.about, draft.bring, before: q),
        ...?draft.bookingHours?.toFields(),
        ...draft.policy.toFields(),
      });
    });
    await QueueAssignmentService.instance.rebalance(_facilityId!);
  }

  /// Sets the facility's working hours. Refused while a queue books outside
  /// the new hours, so no ticket gets a time the facility is closed.
  Future<void> setWorkHours(WorkHours next) async {
    if (!WorkHours.valid(next.start, next.end)) {
      throw StateError('Working hours must be at least 30 minutes.');
    }
    final fac = _db.collection('facilities')
        .doc(await FacilityContext.instance.requireFacilityId());
    // Tickets already given an arrival time the facility would be closed at.
    final open = await _db.collection('bookings')
        .where('facilityId', isEqualTo: fac.id)
        .where('status', isEqualTo: 'waiting').get();
    final stranded = open.docs.where((d) {
      final at = (d.data()['slotStart'] as Timestamp?)?.toDate();
      if (at == null) return false;
      final w = FacilityTime.wall(at);
      final m = w.hour * 60 + w.minute;
      final len = (d.data()['arrivalMinutes'] as num?)?.toInt() ?? 0;
      return !next.contains(m, m + (len < 1 ? 1 : len));
    }).length;
    if (stranded > 0) {
      throw StateError('$stranded tickets already have arrival times outside these hours. Keep the hours until they are served, or cancel that day’s service first.');
    }
    await fac.update(next.toFields());
    // Arrival times are given inside the working hours, so every queue
    // follows them.
    final queues = await fac.collection('queues').get();
    final batch = _db.batch();
    for (final d in queues.docs) {
      if (d.data()['archived'] == true) continue;
      batch.update(d.reference, {
        'startsAtMinutes': next.start,
        'endsAtMinutes': next.end,
        'shift': next.start < 12 * 60 ? 'morning' : 'evening',
      });
    }
    await batch.commit();
  }

  /// Adds a floor to the branch.
  Future<void> addFloor(String name) async {
    final floor = name.trim();
    if (floor.isEmpty) throw StateError('Enter the floor name.');
    if (floor.length > 40) throw StateError('Floor name is too long.');
    if (_floors.contains(floor)) throw StateError('This floor already exists.');
    if (_floors.length >= 20) throw StateError('A branch can have at most 20 floors.');
    await _facility().update({'floors': [..._floors, floor]});
  }

  /// Renames a floor and moves its queues to the new name.
  Future<void> renameFloor(String from, String to) async {
    final floor = to.trim();
    if (floor == from) return;
    if (floor.isEmpty) throw StateError('Enter the floor name.');
    if (floor.length > 40) throw StateError('Floor name is too long.');
    if (_floors.contains(floor)) throw StateError('This floor already exists.');
    final fac = _facility();
    final list = [..._floors];
    final at = list.indexOf(from);
    if (at < 0) return;
    // The new name must exist before queues move to it, then the old one goes.
    await fac.update({'floors': [...list, floor]});
    final using = await fac.collection('queues').where('floor', isEqualTo: from).get();
    final batch = _db.batch();
    for (final q in using.docs) {
      batch.update(q.reference, {'floor': floor});
    }
    await batch.commit();
    list[at] = floor;
    await fac.update({'floors': list});
  }

  /// Removes a floor; refused while a queue is still on it.
  Future<void> removeFloor(String name) async {
    final fac = _facility();
    final using = await fac.collection('queues').where('floor', isEqualTo: name).get();
    if (using.docs.any((d) => d.data()['archived'] != true)) {
      throw StateError('Move the queues on this floor first.');
    }
    await fac.update({'floors': _floors.where((f) => f != name).toList()});
  }

  DocumentReference<Map<String, dynamic>> _facility() {
    final id = _facilityId;
    if (id == null) throw StateError('Facility data has not loaded.');
    return _db.collection('facilities').doc(id);
  }

  Future<void> setActive(int n, bool active) => _ref(n).update({'isActive': active});
  /// Archive instead of deleting ticket history.
  Future<void> delete(int n) async {
    final tickets = await _db.collection('bookings').where('facilityId', isEqualTo: _facilityId)
        .where('queueId', isEqualTo: _ref(n).id).where('status', whereIn: ['waiting', 'called']).limit(1).get();
    if (tickets.docs.isNotEmpty) throw StateError('Finish existing tickets before archiving this queue.');
    await _ref(n).update({'archived': true, 'isActive': false});
    await QueueAssignmentService.instance.rebalance(_facilityId!);
  }
  /// Ticket counts are owned by reservation transactions, not local widgets.
  void recordHandled(int n) {}
}
