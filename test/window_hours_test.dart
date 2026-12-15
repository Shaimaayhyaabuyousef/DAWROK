import 'package:first_project/services/work_hours.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 8:00 AM – 2:00 PM in the facility's time; December is UTC+2.
  const facility = {'workStartMinutes': 8 * 60, 'workEndMinutes': 14 * 60};
  DateTime at(int hour, [int minute = 0]) => DateTime.utc(2026, 12, 12, hour - 2, minute);

  test('the window works during the working hours only', () {
    expect(WorkHours.windowClosed(facility, at(8)), isNull);
    expect(WorkHours.windowClosed(facility, at(13, 59)), isNull);
    expect(WorkHours.windowClosed(facility, at(7, 59)), isNotNull);
    expect(WorkHours.windowClosed(facility, at(14)), isNotNull);
    expect(WorkHours.windowClosed(facility, at(21)),
        'The window opens only during working hours (8:00 AM – 2:00 PM).');
  });

  test('booking hours do not open or close the window', () {
    const queueLike = {
      ...facility,
      'bookingOpensMinutes': 6 * 60,
      'bookingClosesMinutes': 23 * 60,
    };
    // Booking is open at 9 PM, the window is not.
    expect(WorkHours.windowClosed(queueLike, at(21)), isNotNull);
    // Booking may close early; the window keeps working.
    const earlyClose = {...facility, 'bookingOpensMinutes': 8 * 60, 'bookingClosesMinutes': 10 * 60};
    expect(WorkHours.windowClosed(earlyClose, at(12)), isNull);
  });

  test('a facility without working hours is not held back', () {
    expect(WorkHours.windowClosed(const {}, at(3)), isNull);
    expect(WorkHours.windowClosed(null, at(3)), isNull);
  });
}
