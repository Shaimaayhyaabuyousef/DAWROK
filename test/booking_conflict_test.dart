import 'dart:math';

import 'package:first_project/services/booking_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a booking that meets others at the counter waits a random, growing moment', () {
    final r = Random(1);
    for (var tries = 1; tries <= BookingService.maxConflictRetries; tries++) {
      final cap = 200 + 1000 * (tries < 4 ? tries : 4);
      final waits = [for (var i = 0; i < 200; i++) BookingService.conflictWait(tries, r).inMilliseconds];
      expect(waits.every((w) => w >= 200 && w < cap), isTrue);
      // Spread out, so the retries do not meet again.
      expect(waits.toSet().length, greaterThan(100));
    }
  });
}
