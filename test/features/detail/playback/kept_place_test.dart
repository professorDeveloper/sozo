import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/kept_place.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

const _zero = Duration.zero;
const _film = Duration(minutes: 108);
const _middle = Duration(minutes: 42);

HistoryItem _row(Duration at, Duration of) => HistoryItem(
  contentUrl: 'https://example.com/title',
  provider: 'sample',
  title: 'Made-up title',
  isSerial: false,
  positionMs: at.inMilliseconds,
  durationMs: of.inMilliseconds,
  watchedAt: 1,
);

void main() {
  group('where the viewer is', () {
    Duration now({
      Duration playhead = _zero,
      Duration reached = _zero,
      Duration heading = _zero,
    }) => KeptPlace.now(playhead: playhead, reached: reached, heading: heading);

    test('an engine that failed or is gone does not put them at 0:00', () {
      expect(now(reached: _middle), _middle);
    });

    test('a stream still opening is where it was opened for', () {
      expect(now(heading: _middle), _middle);
    });

    test('a server that ignored the opening seek has not moved them', () {
      expect(
        now(playhead: const Duration(seconds: 9), heading: _middle),
        _middle,
      );
    });

    test('a playhead that moves is believed, backwards too', () {
      const back = Duration(minutes: 3);
      expect(now(playhead: back, reached: _middle), back);
    });
  });

  group('where an episode goes on from', () {
    test('the middle, when it was left there', () {
      expect(KeptPlace.resumeFrom(_row(_middle, _film)), _middle);
    });

    test('the start, when it is over, unopened or unknown', () {
      expect(KeptPlace.resumeFrom(_row(_film, _film)), _zero);
      expect(KeptPlace.resumeFrom(_row(_zero, _zero)), _zero);
      expect(KeptPlace.resumeFrom(null), _zero);
    });
  });

  group('what history may say', () {
    test('zero never replaces a place', () {
      final stored = _row(_middle, _film);
      for (final of in [_zero, _film]) {
        expect(
          KeptPlace.toWrite(at: _zero, of: of, stored: stored),
          (at: _middle, of: _film),
          reason: 'left while loading, or after an error',
        );
      }
      expect(
        KeptPlace.toWrite(at: _zero, of: _zero, stored: stored, movedOn: true),
        (at: _middle, of: _film),
        reason: 'the next episode was half watched already',
      );
    });

    test('a length nobody knows leaves a known one alone', () {
      expect(
        KeptPlace.toWrite(
          at: const Duration(seconds: 7),
          of: _zero,
          stored: _row(_middle, _film),
        ),
        (at: _middle, of: _film),
      );
    });

    test('starting over by hand does start over', () {
      expect(
        KeptPlace.toWrite(
          at: _zero,
          of: _film,
          stored: _row(_middle, _film),
          startedOver: true,
        ),
        (at: _zero, of: _film),
      );
    });

    test('a finished one watched again has its new place', () {
      final over = _row(_film - const Duration(seconds: 30), _film);
      const again = Duration(minutes: 5);
      expect(KeptPlace.toWrite(at: again, of: _film, stored: over), (
        at: again,
        of: _film,
      ));
      expect(
        KeptPlace.toWrite(at: _zero, of: _film, stored: over),
        isNull,
        reason: 'opened and closed is not watched again',
      );
    });

    test('a finished next episode is offered from its start', () {
      expect(
        KeptPlace.toWrite(
          at: _zero,
          of: _zero,
          stored: _row(_film, _film),
          movedOn: true,
        ),
        (at: _zero, of: _zero),
      );
    });

    test('the very end is not a place', () {
      expect(
        KeptPlace.toWrite(
          at: _film - const Duration(seconds: 1),
          of: _film,
          stored: null,
        ),
        isNull,
      );
    });

    test('a first viewing is written as it is', () {
      expect(KeptPlace.toWrite(at: _middle, of: _film, stored: null), (
        at: _middle,
        of: _film,
      ));
    });
  });
}
