/// The facility's working hours, set once by its manager from the facility
/// home. Each queue's booking hours (when its tickets get arrival times) must
/// sit inside them.
class WorkHours {
  final int start;
  final int end;
  const WorkHours(this.start, this.end);

  /// Shortest working day that still fits one booking window.
  static const leastMinutes = 30;

  /// The hours stored on a facility, or null when not set yet.
  static WorkHours? of(Map<String, dynamic>? facility) {
    final s = (facility?['workStartMinutes'] as num?)?.toInt();
    final e = (facility?['workEndMinutes'] as num?)?.toInt();
    if (s == null || e == null || !valid(s, e)) return null;
    return WorkHours(s, e);
  }

  static bool valid(int start, int end) =>
      start >= 0 && end <= 1440 && end - start >= leastMinutes;

  /// Whether booking hours [from]–[to] fit inside these working hours.
  bool contains(int from, int to) => from >= start && to <= end && from < to;

  Map<String, int> toFields() => {'workStartMinutes': start, 'workEndMinutes': end};

  /// '8:00 AM – 2:00 PM'
  String get label => '${clock12(start)} – ${clock12(end)}';

  static String clock12(int minutes) {
    final h = (minutes ~/ 60) % 24, m = minutes % 60;
    final hour = h % 12 == 0 ? 12 : h % 12;
    return '$hour:${m.toString().padLeft(2, '0')} ${h >= 12 ? 'PM' : 'AM'}';
  }

  /// Queues whose booking hours fall outside [next], given as
  /// (name, start, end). Working hours cannot shrink past them.
  static List<String> outside(WorkHours next, Iterable<(String, int, int)> queues) => [
        for (final (name, s, e) in queues)
          if (!next.contains(s, e)) name,
      ];
}
