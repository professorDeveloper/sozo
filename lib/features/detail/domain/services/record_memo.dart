/// The last few answers of a slow request, kept in memory for a while.
class RecordMemo<T extends Object> {
  RecordMemo({
    this.size = 20,
    this.keep = const Duration(minutes: 10),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int size;
  final Duration keep;
  final DateTime Function() _now;
  final Map<String, (DateTime, T)> _held = {};

  T? get(String key) {
    final hit = _held[key];
    if (hit == null) return null;
    if (_now().difference(hit.$1) < keep) return hit.$2;
    _held.remove(key);
    return null;
  }

  void put(String key, T value) {
    _held.remove(key);
    _held[key] = (_now(), value);
    if (_held.length > size) _held.remove(_held.keys.first);
  }
}
