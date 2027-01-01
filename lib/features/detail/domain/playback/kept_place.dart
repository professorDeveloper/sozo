import 'package:soplay/features/detail/domain/playback/end_of_stream.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';

/// A place in a film or an episode, and how long that is when it is known.
typedef Place = ({Duration at, Duration of});

/// Keeps a viewer's place from being replaced by an engine's zero.
///
/// An engine says 0:00 when it has failed, when it has only just opened and
/// when it ignored the seek it was given. None of those is where the viewer is.
abstract final class KeptPlace {
  /// Where the viewer is. [playhead] is what the engine says, zero when there
  /// is none or it has failed; [reached] the last place it played at or was
  /// sent to by the viewer; [heading] the place a stream was opened for, until
  /// it has played past it.
  static Duration now({
    required Duration playhead,
    required Duration reached,
    required Duration heading,
  }) {
    final at = playhead > Duration.zero ? playhead : reached;
    return heading > at ? heading : at;
  }

  /// Where an episode goes on from: its start when it is over or was not begun.
  static Duration resumeFrom(HistoryItem? row) =>
      row == null || row.positionMs <= 0 || isOver(row)
      ? Duration.zero
      : Duration(milliseconds: row.positionMs);

  /// What history may say about what is playing, given the row it [stored], or
  /// null to leave that row alone.
  ///
  /// [startedOver]: the viewer went back to the start by hand. [movedOn]: this
  /// is the episode after one that has ended, which Continue should now offer.
  static Place? toWrite({
    required Duration at,
    required Duration of,
    required HistoryItem? stored,
    bool startedOver = false,
    bool movedOn = false,
  }) {
    if (of > Duration.zero && at >= of - EndOfStreamDetector.nearEnd) {
      return null;
    }
    if (startedOver) return (at: at, of: of);
    // A stream of unknown length cannot be resumed, so it says nothing about
    // the place either.
    final kept = resumeFrom(stored);
    if (kept > Duration.zero && (at <= Duration.zero || of <= Duration.zero)) {
      return (at: kept, of: Duration(milliseconds: stored!.durationMs));
    }
    if (at <= Duration.zero && !movedOn && stored != null && isOver(stored)) {
      return null;
    }
    return (at: at, of: of);
  }
}
