import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// The floor each queue is on, read from the queue itself so a ticket always
/// shows where its service is now, even if the branch moved it.
class QueueFloors {
  QueueFloors._();
  static final instance = QueueFloors._();

  final _floors = <String, String>{};
  final _loading = <String>{};

  /// Bumps when a floor arrives, so widgets showing it can rebuild.
  final changed = ValueNotifier<int>(0);

  static String _key(String fid, String qid) => '$fid/$qid';

  /// Puts a known floor in the cache (tests and screenshots).
  @visibleForTesting
  void seed(String fid, String qid, String floor) {
    _floors[_key(fid, qid)] = floor;
    changed.value++;
  }

  /// The floor already known for this queue, or '' when unknown or none.
  String cached(String? fid, String? qid) =>
      fid == null || qid == null ? '' : _floors[_key(fid, qid)] ?? '';

  /// Reads the queue's floor once; later calls use the cache.
  Future<String> load(String? fid, String? qid) async {
    if (fid == null || qid == null || fid.isEmpty || qid.isEmpty) return '';
    final key = _key(fid, qid);
    final known = _floors[key];
    if (known != null || !_loading.add(key)) return known ?? '';
    try {
      final q = await FirebaseFirestore.instance
          .doc('facilities/$fid/queues/$qid')
          .get();
      final floor = (q.data()?['floor'] as String?)?.trim() ?? '';
      _floors[key] = floor;
      if (floor.isNotEmpty) changed.value++;
      return floor;
    } catch (_) {
      return '';
    } finally {
      _loading.remove(key);
    }
  }
}

/// A branch's floor names, cleaned for display and storage.
List<String> cleanFloors(Iterable<Object?> raw) {
  final out = <String>[];
  for (final f in raw) {
    final name = (f is String ? f : '').trim();
    if (name.isEmpty || name.length > 40 || out.contains(name)) continue;
    out.add(name);
    if (out.length == 20) break;
  }
  return out;
}
