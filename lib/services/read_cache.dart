/// Keeps the result of a read for a short time, so data that rarely changes
/// (categories, the facility list the assistant searches) is read once per
/// [ttl] instead of on every screen open or every question.
///
/// A failed read is not kept: the next call tries again.
class ReadCache {
  ReadCache._();

  static final Map<String, (DateTime, Future<Object?>)> _store = {};

  static Future<T> get<T>(
    String key,
    Duration ttl,
    Future<T> Function() load, {
    DateTime Function() now = DateTime.now,
  }) {
    final hit = _store[key];
    if (hit != null && now().isBefore(hit.$1)) return hit.$2.then((v) => v as T);
    final future = load();
    _store[key] = (now().add(ttl), future);
    future.then((_) {}, onError: (Object _) {
      if (identical(_store[key]?.$2, future)) _store.remove(key);
    });
    return future;
  }

  /// Drops one entry (after a change the user made) or everything (sign-out).
  static void forget([String? key]) => key == null ? _store.clear() : _store.remove(key);
}
