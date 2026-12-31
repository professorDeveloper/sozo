/// What the desktop player does so that a plain laptop keeps up: how much it
/// opens, how much it keeps in memory, and when to ask less of the machine.
library;

import 'package:soplay/core/player/quality_preference.dart';

/// The tallest picture Auto opens on a display of [displayHeight] physical
/// pixels, null for no limit. 4K on a 1080p panel is four times the decoding
/// for a picture nobody can see.
int? autoCeilingFor(double displayHeight) =>
    displayHeight > 0 && displayHeight <= 1200 ? 1080 : null;

/// `hls-bitrate` for Auto under a 1080p ceiling. Wider than the 7 Mbps a
/// chosen 1080p gets, so a heavy 1080p is not traded for 720p, and below where
/// 1440p and 4K renditions start.
const String kAutoHdBitrate = '10000000';

/// mpv options for a computer.
///
/// `cache-on-disk`: media_kit turns it on, and then `demuxer-max-bytes` counts
/// only packet metadata ("50 MB per hour of media is typical", mpv manual), so
/// the whole film is fetched ahead and written to the disk. Off, the cache is
/// what these two sizes say: 128 MiB at most, of which the larger part is
/// ahead of the playhead.
const Map<String, String> kDesktopCacheOptions = {
  'cache-on-disk': 'no',
  'demuxer-max-bytes': '${96 * 1024 * 1024}',
  'demuxer-max-back-bytes': '${32 * 1024 * 1024}',
};

/// What the engine says about itself at one moment.
class PlaybackLoad {
  const PlaybackLoad({
    required this.dropped,
    required this.fps,
    required this.hwdec,
  });

  /// Frames given up on since the file was opened.
  final int dropped;

  /// Of the file; 0 when it does not say.
  final double fps;

  /// mpv's `hwdec-current`: "no", "d3d11va", "d3d11va-copy"…
  final String hwdec;
}

/// Tells a machine that cannot keep up from one that hiccuped.
class FrameDropWatch {
  FrameDropWatch({
    this.share = 0.12,
    this.badInARow = 2,
    this.settle = const Duration(seconds: 6),
  });

  /// The part of a sample's frames that may be lost before it counts as bad.
  final double share;
  final int badInARow;

  /// Left alone after a start, a seek or a pause: catching up drops frames.
  final Duration settle;

  Duration? _since;
  Duration? _lastAt;
  int _lastDropped = 0;
  int _bad = 0;

  void restart() {
    _since = null;
    _lastAt = null;
    _bad = 0;
  }

  /// True when the machine has been behind for [badInARow] samples running.
  bool observe(PlaybackLoad load, Duration now) {
    final since = _since ??= now;
    final last = _lastAt;
    final before = _lastDropped;
    if (now - since < settle) return false;
    _lastAt = now;
    _lastDropped = load.dropped;
    if (last == null || now <= last || load.dropped < before) return false;
    final seconds = (now - last).inMilliseconds / 1000;
    final fps = load.fps > 0 ? load.fps : 24;
    final lost = (load.dropped - before) / (fps * seconds);
    _bad = lost >= share ? _bad + 1 : 0;
    if (_bad < badInARow) return false;
    restart();
    return true;
  }
}

enum PcRelief {
  /// Hardware decoding through system memory instead of a texture shared with
  /// ANGLE, which some integrated graphics are bad at.
  copyBack,

  /// One rung down.
  lowerQuality,

  /// Let the decoder skip frames nothing else depends on. Choppy, but the
  /// picture stays with the sound; mpv advises it for slow systems only.
  skipFrames,
}

/// The next thing to try on a machine that keeps dropping frames, or null.
PcRelief? nextRelief({
  required String hwdec,
  required int? height,
  required bool canLower,
  required Set<PcRelief> done,
}) {
  final big = height != null && height > 1080;
  if (big && canLower) return PcRelief.lowerQuality;
  final shared = hwdec.isNotEmpty && hwdec != 'no' && !hwdec.endsWith('-copy');
  if (shared && !done.contains(PcRelief.copyBack)) return PcRelief.copyBack;
  // Under 480p the picture costs little; what is left is the machine itself.
  if (canLower && (height == null || height > 480)) {
    return PcRelief.lowerQuality;
  }
  return done.contains(PcRelief.skipFrames) ? null : PcRelief.skipFrames;
}

/// Auto's preference on this display: the [ceiling] itself when what would
/// play is taller, otherwise nothing changes.
int cappedAuto(int preference, {required int height, required int? ceiling}) =>
    preference == QualityPreference.auto && ceiling != null && height > ceiling
    ? ceiling
    : preference;
