import 'package:first_project/services/read_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(ReadCache.forget);

  test('a read is reused until it expires', () async {
    var reads = 0, clock = DateTime(2026, 12, 18, 9);
    Future<int> load() async => ++reads;
    DateTime now() => clock;
    expect(await ReadCache.get('k', const Duration(minutes: 10), load, now: now), 1);
    clock = clock.add(const Duration(minutes: 9));
    expect(await ReadCache.get('k', const Duration(minutes: 10), load, now: now), 1);
    clock = clock.add(const Duration(minutes: 2));
    expect(await ReadCache.get('k', const Duration(minutes: 10), load, now: now), 2);
    expect(reads, 2);
  });

  test('callers at the same time share one read', () async {
    var reads = 0;
    Future<int> load() async {
      reads++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return reads;
    }
    final all = await Future.wait([
      for (var i = 0; i < 50; i++) ReadCache.get('k', const Duration(minutes: 1), load),
    ]);
    expect(all.toSet(), {1});
    expect(reads, 1);
  });

  test('a failed read is tried again', () async {
    var reads = 0;
    Future<int> load() async {
      reads++;
      if (reads == 1) throw StateError('offline');
      return reads;
    }
    await expectLater(ReadCache.get('k', const Duration(minutes: 1), load), throwsStateError);
    await Future<void>.delayed(Duration.zero);
    expect(await ReadCache.get('k', const Duration(minutes: 1), load), 2);
  });
}
