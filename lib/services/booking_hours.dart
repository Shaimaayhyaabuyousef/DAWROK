import 'facility_time.dart';
import 'work_hours.dart';

/// When citizens may make a booking in a queue: the hours of the day the
/// booking service is open. Arrival times themselves fall in the facility's
/// working hours; these hours only limit when the booking can be made.
class BookingHours {
  final int opens;
  final int closes;
  const BookingHours(this.opens, this.closes);

  static bool valid(int opens, int closes) =>
      opens >= 0 && closes <= 1440 && closes > opens;

  /// The queue's booking hours, or null for older queues without them
  /// (booking is then open all day, as before).
  static BookingHours? of(Map<String, dynamic>? queue) {
    final o = (queue?['bookingOpensMinutes'] as num?)?.toInt();
    final c = (queue?['bookingClosesMinutes'] as num?)?.toInt();
    if (o == null || c == null || !valid(o, c)) return null;
    return BookingHours(o, c);
  }

  bool openAt(DateTime now) {
    final w = FacilityTime.wall(now);
    final m = w.hour * 60 + w.minute;
    return m >= opens && m < closes;
  }

  String get label => '${WorkHours.clock12(opens)} – ${WorkHours.clock12(closes)}';

  Map<String, int> toFields() => {'bookingOpensMinutes': opens, 'bookingClosesMinutes': closes};

  /// Why booking is closed right now, for the citizen; null when open.
  static String? closedReason(Map<String, dynamic>? queue, DateTime now) {
    final h = of(queue);
    if (h == null || h.openAt(now)) return null;
    final w = FacilityTime.wall(now);
    final m = w.hour * 60 + w.minute;
    return m < h.opens
        ? 'Booking opens at ${WorkHours.clock12(h.opens)}'
        : 'Booking has closed for today. It opens at ${WorkHours.clock12(h.opens)}';
  }
}
