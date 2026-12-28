// Finding the thumbnail cue for a scrub position without walking the track.
//
// A two-hour film with five-second cues is around 1440 of them, and the player
// walked the whole list on every pointer sample of a scrub — on the thread
// drawing the next frame. These pin the replacement against the walk it
// replaced: a hint, then a binary search by `start`, then the walk as a
// fallback, and the answer has to be the same one in every case.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/vtt_thumbnails.dart';
import 'package:soplay/features/detail/presentation/pages/player_page.dart';

void main() {
  /// The walk [vttCueIndexAt] replaced, kept here as the reference answer.
  int reference(List<VttThumbnail> cues, Duration position) {
    for (var i = 0; i < cues.length; i++) {
      if (cues[i].contains(position)) return i;
    }
    return -1;
  }

  VttThumbnail cue(int startMs, int endMs) => VttThumbnail(
    start: Duration(milliseconds: startMs),
    end: Duration(milliseconds: endMs),
    imageUrl: 'sheet.jpg#$startMs',
  );

  /// A two-hour film at five seconds a cue, contiguous, as every generator
  /// writes them.
  final film = [for (var i = 0; i < 1440; i++) cue(i * 5000, (i + 1) * 5000)];

  test('an empty track has nothing to find', () {
    expect(vttCueIndexAt(const [], const Duration(seconds: 12)), -1);
  });

  test('the same cue as the walk, for 200 positions over 1440 cues', () {
    final random = Random(20251229);
    final total = film.last.end.inMilliseconds;
    var hint = -1;
    for (var i = 0; i < 200; i++) {
      final at = Duration(milliseconds: random.nextInt(total));
      final found = vttCueIndexAt(film, at, hint: hint);
      expect(found, reference(film, at), reason: '$at');
      hint = found;
    }
  });

  test('before the first cue and after the last one', () {
    // The end of the film is the position a scrub spends the most time near,
    // so the past-the-end miss has to be an honest -1 rather than the last
    // cue: the card would show a frame from a minute earlier.
    final gapped = [cue(5000, 10000), cue(10000, 15000)];
    expect(vttCueIndexAt(gapped, Duration.zero), -1);
    expect(vttCueIndexAt(gapped, const Duration(milliseconds: 4999)), -1);
    expect(vttCueIndexAt(gapped, const Duration(milliseconds: 5000)), 0);
    expect(vttCueIndexAt(gapped, const Duration(milliseconds: 14999)), 1);
    expect(vttCueIndexAt(gapped, const Duration(milliseconds: 15000)), -1);
    expect(vttCueIndexAt(gapped, const Duration(hours: 3)), -1);
  });

  test('a gap between cues is a miss, not the cue on either side', () {
    final gapped = [cue(0, 4000), cue(6000, 10000)];
    expect(vttCueIndexAt(gapped, const Duration(milliseconds: 5000)), -1);
    expect(
      vttCueIndexAt(gapped, const Duration(milliseconds: 5000), hint: 0),
      -1,
    );
  });

  test('a stale hint from another track cannot return the wrong picture', () {
    // _lastVttIndex is never reset between episodes, so the hint is checked
    // for being in range AND for actually covering the position before it is
    // believed.
    expect(vttCueIndexAt(film, const Duration(seconds: 12), hint: 9999), 2);
    expect(vttCueIndexAt(film, const Duration(seconds: 12), hint: 700), 2);
    expect(vttCueIndexAt(film, const Duration(seconds: 12), hint: -1), 2);
  });

  test('every cue of the track is reachable, from any hint', () {
    for (var i = 0; i < film.length; i++) {
      final mid = Duration(milliseconds: i * 5000 + 2500);
      expect(vttCueIndexAt(film, mid, hint: (i * 7) % film.length), i);
    }
  });

  test('a track written out of order still answers, by falling back', () {
    // WebVTT is chronological in practice but nothing enforces it, and a
    // binary search over an unsorted list can walk past the cue that covers
    // the position. Being slow there is fine; being wrong is not.
    final shuffled = [cue(10000, 15000), cue(0, 5000), cue(5000, 10000)];
    for (final at in [1000, 6000, 11000, 16000]) {
      final position = Duration(milliseconds: at);
      expect(
        vttCueIndexAt(shuffled, position),
        reference(shuffled, position),
        reason: '$at',
      );
    }
  });

  test('overlapping cues resolve to the same one the walk picked', () {
    final overlapping = [cue(0, 8000), cue(5000, 12000)];
    for (final at in [0, 4999, 5000, 7999, 8000, 11999, 12000]) {
      final position = Duration(milliseconds: at);
      expect(
        vttCueIndexAt(overlapping, position),
        reference(overlapping, position),
        reason: '$at',
      );
    }
  });
}
