/// What a facility writes about one of its services: what the service is,
/// and what a citizen should bring. Both are optional.
class ServiceInfo {
  /// Longest description a facility may write.
  static const aboutMax = 400;

  /// Longest "what to bring" note a facility may write.
  static const bringMax = 300;

  /// [value] as clean text: trimmed, inner runs of spaces folded, and cut to
  /// [max] characters. Anything that is not text reads as ''.
  static String text(Object? value, int max) {
    if (value is! String) return '';
    final lines = value
        .split('\n')
        .map((l) => l.trim().replaceAll(RegExp(r'[ \t]+'), ' '))
        .where((l) => l.isNotEmpty)
        .join('\n');
    return lines.length > max ? lines.substring(0, max).trimRight() : lines;
  }

  /// The fields to save for a service. A text is written only when it has
  /// something to say, or to clear one saved [before], so queues without
  /// these texts keep exactly the fields they had.
  static Map<String, String> fields(String about, String bring,
      {Map<String, dynamic>? before}) {
    final a = text(about, aboutMax), b = text(bring, bringMax);
    bool had(String k) => text(before?[k], 1000).isNotEmpty;
    return {
      if (a.isNotEmpty || had('about')) 'about': a,
      if (b.isNotEmpty || had('bring')) 'bring': b,
    };
  }
}
