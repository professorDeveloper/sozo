/// The episode to offer next once episodes were marked by hand.
abstract final class NextUp {
  /// The first episode after [after] that is not in [watched], or null when
  /// the run ends there.
  ///
  /// [loaded] is what the list holds. [last] is the run's last number when
  /// that is only part of it: the next episode may then be on a page nobody
  /// has opened, and is taken to be the next number.
  static int? following(
    int after, {
    required Set<int> watched,
    required Iterable<int> loaded,
    int? last,
  }) {
    final ahead = [
      for (final n in loaded)
        if (n > after && !watched.contains(n)) n,
    ]..sort();
    if (last == null) return ahead.firstOrNull;

    var next = after + 1;
    while (next <= last && watched.contains(next)) {
      next++;
    }
    if (next > last) return null;
    // A gap in the numbering inside the window: the number does not exist, the
    // one after the gap does.
    final reachesBack = loaded.any((n) => n <= next);
    return reachesBack && ahead.isNotEmpty ? ahead.first : next;
  }
}
