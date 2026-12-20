/// What the app remembers, until it is closed, about moving a title from a
/// source that failed to one that plays.
///
/// Every move opens a new player, so this has to outlive each of them: without
/// it two sources that both fail would hand a viewer back and forth for ever.
class SourceFailover {
  SourceFailover();

  static final SourceFailover instance = SourceFailover();

  /// Moves made for someone before they are asked again.
  static const int maxMoves = 3;

  final Map<String, Set<String>> _failed = {};
  final Map<String, int> _moves = {};
  final Set<String> _declined = {};

  static String _key(String title, int? episode) =>
      '${title.trim().toLowerCase()}#${episode ?? 0}';

  /// Records that [provider] could not play this, and says whether to move on
  /// without being asked.
  bool shouldMove(String title, int? episode, String provider) {
    final key = _key(title, episode);
    (_failed[key] ??= {}).add(provider);
    return !_declined.contains(key) && (_moves[key] ?? 0) < maxMoves;
  }

  /// The sources that already failed this, so none is tried twice.
  Set<String> failedFor(String title, int? episode) =>
      Set.unmodifiable(_failed[_key(title, episode)] ?? const <String>{});

  /// The other source may spell the title its own way. What is known about
  /// [title] follows it there, or the count would start again at every move.
  void moved(String title, int? episode, String newTitle) {
    final from = _key(title, episode);
    final to = _key(newTitle, episode);
    _moves[to] = (_moves[from] ?? 0) + 1;
    if (from != to) {
      (_failed[to] ??= {}).addAll(_failed[from] ?? const {});
    }
  }

  /// The viewer said no. They are not asked again about this one.
  void decline(String title, int? episode) =>
      _declined.add(_key(title, episode));

  /// It played: an error later on is a new one.
  void played(String title, int? episode) {
    final key = _key(title, episode);
    _moves.remove(key);
    _failed.remove(key);
  }
}
