/// How long a live channel is opened again by itself.
///
/// One that showed a picture and dropped is opened again for as long as it
/// keeps coming back. One that shows nothing is given up on after a few opens:
/// nobody can tell a loading screen that will never end from a slow one.
class ChannelRetries {
  /// Opens in a row that may show nothing: for a channel that has not shown
  /// anything yet, and for one that has.
  static const int silentOpens = 4;
  static const int silentOpensOnceShown = 8;

  /// How long a picture has to move to count as one.
  static const Duration steady = Duration(seconds: 3);

  int _silent = 0;
  bool _shown = false;
  Duration? _position;
  Duration? _from;
  Duration _to = Duration.zero;

  /// How many opens in a row have shown nothing, this one included.
  int get attempt => _silent;

  /// The first reopen takes the same address, which is quickest. After that the
  /// source is asked again: the address may carry a token that has expired.
  bool get wantsNewLink => _silent > 1;

  /// From the player's own clock of events; a playhead that moves is a picture.
  void observe({
    required Duration position,
    required bool playing,
    required Duration now,
  }) {
    if (!playing) return;
    final before = _position;
    _position = position;
    if (before == null || before == position) return;
    _from ??= now;
    _to = now;
  }

  /// The channel failed. Whether to open it once more.
  bool again() {
    final from = _from;
    if (from != null && _to - from >= steady) {
      _silent = 0;
      _shown = true;
    }
    _position = null;
    _from = null;
    return ++_silent <= (_shown ? silentOpensOnceShown : silentOpens);
  }

  void reset() {
    _silent = 0;
    _shown = false;
    _position = null;
    _from = null;
  }
}
