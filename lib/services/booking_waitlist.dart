import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'queue_schedule.dart';
import 'server_clock.dart';

/// A full service day the citizen asked to hear about.
typedef WaitlistEntry = ({String facilityId, String queueId, String dayKey, String service});

/// Lets a citizen join a list for a full service day. When places free up
/// (someone cancels), the first people on the list are told so they can book.
/// The list only alerts: booking itself stays first come, first served.
class BookingWaitlist {
  BookingWaitlist._();
  static final instance = BookingWaitlist._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static const _prefsKey = 'dawrok_waitlist';

  /// Set when a place frees up for an entry; screens show it as an alert.
  final freed = ValueNotifier<WaitlistEntry?>(null);

  static DocumentReference<Map<String, dynamic>> _doc(
    String fid,
    String qid,
    String dayKey,
    String uid,
  ) => _db
      .collection('facilities')
      .doc(fid)
      .collection('queues')
      .doc(qid)
      .collection('waitlist')
      .doc('${dayKey}_$uid');

  static String? get _uid => FirebaseAuth.instance.currentUser?.uid;

  static Future<List<WaitlistEntry>> _saved() async {
    final uid = _uid;
    if (uid == null) return [];
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList('$_prefsKey/$uid') ?? const [];
    final today = QueueSchedule.dayKey(ServerClock.estimate);
    return [
      for (final r in raw)
        if (jsonDecode(r) case {
          'f': String f,
          'q': String q,
          'd': String d,
          's': String s,
        } when d.compareTo(today) >= 0)
          (facilityId: f, queueId: q, dayKey: d, service: s),
    ];
  }

  static Future<void> _store(List<WaitlistEntry> entries) async {
    final uid = _uid;
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('$_prefsKey/$uid', [
      for (final e in entries)
        jsonEncode({'f': e.facilityId, 'q': e.queueId, 'd': e.dayKey, 's': e.service}),
    ]);
  }

  static Future<bool> isJoined(String fid, String qid, String dayKey) async =>
      (await _saved()).any(
        (e) => e.facilityId == fid && e.queueId == qid && e.dayKey == dayKey,
      );

  static Future<void> join(
    String fid,
    String qid,
    String dayKey,
    String service,
  ) async {
    final uid = _uid;
    if (uid == null) throw StateError('Sign in as a citizen to book.');
    await _doc(fid, qid, dayKey, uid).set({
      'dayKey': dayKey,
      'createdAt': FieldValue.serverTimestamp(),
    });
    final entries = await _saved()
      ..removeWhere((e) => e.facilityId == fid && e.queueId == qid && e.dayKey == dayKey)
      ..add((facilityId: fid, queueId: qid, dayKey: dayKey, service: service));
    await _store(entries);
    await instance.watch();
  }

  static Future<void> leave(String fid, String qid, String dayKey) async {
    final uid = _uid;
    if (uid == null) return;
    final entries = await _saved();
    final had = entries.any(
      (e) => e.facilityId == fid && e.queueId == qid && e.dayKey == dayKey,
    );
    if (!had) return;
    try {
      await _doc(fid, qid, dayKey, uid).delete();
    } catch (e) {
      debugPrint('Waitlist entry not removed: $e');
    }
    entries.removeWhere(
      (e) => e.facilityId == fid && e.queueId == qid && e.dayKey == dayKey,
    );
    await _store(entries);
    await instance.watch();
  }

  /// This citizen's place in the list (1 = first), or null if not on it.
  static Future<int?> rank(String fid, String qid, String dayKey) async {
    final uid = _uid;
    if (uid == null) return null;
    final list = await _db
        .collection('facilities')
        .doc(fid)
        .collection('queues')
        .doc(qid)
        .collection('waitlist')
        .where('dayKey', isEqualTo: dayKey)
        .get();
    final ordered = list.docs.toList()
      ..sort((a, b) {
        final ta = (a.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        final tb = (b.data()['createdAt'] as Timestamp?)?.millisecondsSinceEpoch ?? 0;
        return ta != tb ? ta.compareTo(tb) : a.id.compareTo(b.id);
      });
    final i = ordered.indexWhere((d) => d.id == '${dayKey}_$uid');
    return i < 0 ? null : i + 1;
  }

  final List<StreamSubscription<Object?>> _subs = [];
  final Set<String> _told = {};

  /// Watches the day counters of the saved entries and tells the citizen
  /// when enough places are free for their place in the list.
  Future<void> watch() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final entries = await _saved();
    for (final e in entries) {
      final queue = _db
          .collection('facilities')
          .doc(e.facilityId)
          .collection('queues')
          .doc(e.queueId);
      Map<String, dynamic>? q;
      Map<String, dynamic>? day;
      Future<void> check() async {
        final capacity = (q?['capacity'] as num?)?.toInt() ?? 0;
        if (day == null || capacity < 1) return;
        final used = ((day!['reserved'] as num?)?.toInt() ?? 0) -
            ((day!['cancelled'] as num?)?.toInt() ?? 0) -
            ((day!['rewardReserved'] as num?)?.toInt() ?? 0);
        final free = capacity - used;
        if (free < 1) {
          _told.remove('${e.queueId}/${e.dayKey}');
          return;
        }
        final place = await rank(e.facilityId, e.queueId, e.dayKey);
        if (place != null && place <= free && _told.add('${e.queueId}/${e.dayKey}')) {
          freed.value = e;
        }
      }

      _subs.add(queue.snapshots().listen((d) {
        q = d.data();
        check();
      }, onError: (_) {}));
      _subs.add(queue.collection('days').doc(e.dayKey).snapshots().listen((d) {
        day = d.data();
        check();
      }, onError: (_) {}));
    }
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    _told.clear();
    freed.value = null;
  }
}
