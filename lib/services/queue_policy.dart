/// Booking rules a facility chooses for one service (queue document).
class QueuePolicy {
  /// Length of each arrival window, in minutes.
  final int arrivalMinutes;

  /// Minutes a called visitor gets after their arrival window before they
  /// may be marked absent.
  final int graceMinutes;

  /// How many days after today citizens may book (0 = today only).
  final int bookAheadDays;

  /// Weekdays the service works, as DateTime.weekday (Monday = 1 … Sunday = 7).
  final List<int> openDays;

  /// The least time between booking and the start of the arrival window, so
  /// the citizen has time to get there.
  final int noticeMinutes;

  static const arrivalChoices = [5, 10, 15];

  /// Values saved by earlier versions; still honoured until edited.
  static const _arrivalAllowed = [5, 10, 15, 30, 45, 60];
  static const graceChoices = [5, 10, 15, 20];
  static const allDays = [1, 2, 3, 4, 5, 6, 7];
  static const noticeChoices = [15, 30, 60];
  static const defaultNotice = 30;

  /// How early a citizen may say they have arrived, to be served before
  /// their window when a counter is free.
  static const earlyArrival = Duration(hours: 2);

  /// Cancelling closer than this to the arrival window counts as late.
  static const lateCancel = Duration(minutes: 15);
  static const lateCancelPoints = 2;

  const QueuePolicy({
    this.arrivalMinutes = 15,
    this.graceMinutes = 10,
    this.bookAheadDays = 0,
    this.openDays = allDays,
    this.noticeMinutes = defaultNotice,
  });

  factory QueuePolicy.of(Map<String, dynamic>? q) {
    final arrival = (q?['arrivalMinutes'] as num?)?.toInt() ?? 15;
    final notice = (q?['noticeMinutes'] as num?)?.toInt() ?? defaultNotice;
    final days = (q?['openDays'] as List?)
            ?.whereType<num>()
            .map((d) => d.toInt())
            .where(allDays.contains)
            .toSet()
            .toList() ??
        [...allDays];
    days.sort();
    return QueuePolicy(
      arrivalMinutes: _arrivalAllowed.contains(arrival) ? arrival : 15,
      graceMinutes: ((q?['graceMinutes'] as num?)?.toInt() ?? 10).clamp(0, 60),
      bookAheadDays: ((q?['bookAheadDays'] as num?)?.toInt() ?? 0).clamp(0, 7),
      openDays: days.isEmpty ? allDays : days,
      noticeMinutes: noticeChoices.contains(notice) ? notice : defaultNotice,
    );
  }

  Map<String, dynamic> toFields() => {
    'arrivalMinutes': arrivalMinutes,
    'graceMinutes': graceMinutes,
    'bookAheadDays': bookAheadDays,
    'openDays': openDays,
    'noticeMinutes': noticeMinutes,
  };

  bool opensOn(int weekday) => openDays.contains(weekday);
}
