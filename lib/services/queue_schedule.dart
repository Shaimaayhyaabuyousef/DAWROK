import 'facility_time.dart';

/// Shared local-time slot generation and UTC persistence keys.
class QueueSchedule {
  static String clock(int minutes) =>
      '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

  static String dayKey(DateTime time) {
    final utc = FacilityTime.wall(time);
    return '${utc.year}${utc.month.toString().padLeft(2, '0')}${utc.day.toString().padLeft(2, '0')}';
  }

  /// An instant at local noon [offset] facility days after [now]'s day.
  static DateTime dayFrom(DateTime now, int offset) {
    final wall = FacilityTime.wall(now);
    final noon = DateTime.utc(wall.year, wall.month, wall.day + offset, 12);
    // Local noon is 9–10 UTC: subtract the zone offset to get the instant.
    return noon.subtract(FacilityTime.wall(noon).difference(noon));
  }

  /// Key of the facility day [days] days before [now]'s day. Screens that
  /// work on current tickets read from this day on; older tickets are history.
  static String since(DateTime now, int days) => dayKey(dayFrom(now, -days));

  /// Weekday (Monday = 1) of the facility day containing [time].
  static int weekday(DateTime time) => FacilityTime.wall(time).weekday;

  /// Assign by the queue's reservation counter, never by a citizen-selected
  /// time. Capacity is spread over the day's arrival windows of [arrival]
  /// minutes. Windows that have elapsed are skipped; the appointment remains
  /// an estimate. [day] is any instant on the wanted day (today if null).
  static DateTime? nextBooking({
    required int start,
    required int end,
    required int capacity,
    required int reserved,
    required DateTime now,
    int arrival = 30,
    DateTime? day,
  }) {
    if (capacity < 1 || reserved < 0) return null;
    final windows = _windows(start, end, day ?? now, arrival);
    if (windows.isEmpty) return null;
    final remaining = windows.where((t) => t.isAfter(now)).toList();
    if (remaining.isEmpty) return null;
    final perWindow = (capacity + windows.length - 1) ~/ windows.length;
    final index = (reserved ~/ perWindow).clamp(0, windows.length - 1);
    final planned = windows[index];
    return planned.isAfter(remaining.first) ? planned : remaining.first;
  }

  static List<DateTime> availableSlots(
    int start,
    int end,
    DateTime now, {
    int arrival = 30,
    DateTime? day,
  }) {
    if (start < 0 || end > 1440 || start >= end) return [];
    return _windows(start, end, day ?? now, arrival)
        .where((t) => t.isAfter(now))
        .toList();
  }

  /// Every arrival window of the day containing [on], passed or not.
  static List<DateTime> windows(int start, int end, DateTime on, int arrival) =>
      _windows(start, end, on, arrival);

  /// Places in each window: the day's capacity spread evenly, rounded up.
  static int perWindow(int capacity, int windowCount) =>
      windowCount < 1 || capacity < 1 ? 0 : (capacity + windowCount - 1) ~/ windowCount;

  /// The day's arrival windows: from the first five-minute mark at or after
  /// [start], every [arrival] minutes, each ending by [end].
  static List<DateTime> _windows(int start, int end, DateTime on, int arrival) {
    if (start < 0 || end > 1440 || start >= end || arrival < 5) return [];
    final wall = FacilityTime.wall(on);
    final midnight = DateTime.utc(wall.year, wall.month, wall.day);
    final slots = <DateTime>[];
    int? first;
    // Iterate absolute instants so skipped/repeated wall hours follow the zone.
    for (int m = -180; m < 1440 - 120; m += 5) {
      final instant = midnight.add(Duration(minutes: m));
      final local = FacilityTime.wall(instant);
      final minute = local.hour * 60 + local.minute;
      if (local.day != wall.day || minute < start) continue;
      first ??= minute;
      if ((minute - first) % arrival == 0 && minute + arrival <= end) {
        slots.add(instant);
      }
    }
    return slots;
  }
}
