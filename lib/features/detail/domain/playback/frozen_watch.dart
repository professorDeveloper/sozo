/// Notices a picture that has stopped and will not start by itself.
///
/// AVPlayer says nothing when a server stops answering mid-film: no error,
/// still "playing", a ring that turns for ever. ExoPlayer and libmpv time such
/// a request out on their own.
class FrozenWatch {
  /// How long with nothing played and nothing downloaded. A slow connection
  /// still downloads, so it is never taken for a dead one.
  static const Duration patience = Duration(seconds: 12);

  /// A longer silence between two looks is the app having been asleep.
  static const Duration _asleep = Duration(seconds: 4);

  Duration? _position;
  Duration? _bufferedTo;
  Duration _since = Duration.zero;
  Duration _lastLook = Duration.zero;

  /// Looked at about once a second. True once per [patience] of nothing.
  bool observe({
    required bool playing,
    required Duration position,
    required Duration bufferedTo,
    required Duration now,
  }) {
    final slept = now - _lastLook > _asleep;
    _lastLook = now;
    if (!playing ||
        slept ||
        position != _position ||
        bufferedTo != _bufferedTo) {
      _position = playing ? position : null;
      _bufferedTo = bufferedTo;
      _since = now;
      return false;
    }
    if (now - _since < patience) return false;
    _since = now;
    return true;
  }
}
