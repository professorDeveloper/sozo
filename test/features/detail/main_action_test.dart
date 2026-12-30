// What the main button of a title offers, from the last thing watched or read
// of it and what is known of the run.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/main_action.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

const _minute = 60000;

HistoryItem _episode(
  int number, {
  int minutes = 10,
  bool finale = false,
  int? next,
  String? place,
  String? nextPlace,
}) => HistoryItem(
  contentUrl: 'u',
  provider: 'p',
  title: 't',
  isSerial: true,
  episodeNumber: number,
  positionMs: minutes * _minute,
  durationMs: 24 * _minute,
  watchedAt: 1,
  isFinale: finale,
  nextEpisode: next,
  place: place,
  nextPlace: nextPlace,
);

HistoryItem _film(int minutes) => HistoryItem(
  contentUrl: 'u',
  provider: 'p',
  title: 't',
  positionMs: minutes * _minute,
  durationMs: 100 * _minute,
  watchedAt: 1,
);

HistoryItem _chapter(int number, {required int page, bool finale = false}) =>
    HistoryItem(
      contentUrl: 'u',
      provider: 'mn:x',
      title: 't',
      isSerial: true,
      episodeNumber: number,
      episodeLabel: 'Chapter $number',
      positionMs: page,
      durationMs: 20,
      watchedAt: 1,
      mediaType: 'manga',
      isFinale: finale,
    );

KnownRun _run(int from, int to, {int? total}) => KnownRun(
  episodes: [
    for (var i = from; i <= to; i++)
      EpisodeEntity(episode: i, label: 'Chapter $i', mediaRef: '$i'),
  ],
  total: total ?? to - from + 1,
);

void main() {
  const none = KnownRun();
  const start = MainActionKind.start;
  const resume = MainActionKind.resume;
  const next = MainActionKind.next;
  const again = MainActionKind.again;

  final rows =
      <(String, HistoryItem?, bool, bool, KnownRun, MainActionKind, int?)>[
        // what, last watched, reader, marked read, run, action, number
        ('nothing watched', null, false, false, none, start, null),
        (
          'nothing watched, list known',
          null,
          false,
          false,
          _run(1, 9),
          start,
          1,
        ),
        ('nothing read', null, true, false, _run(1, 9), start, null),
        ('a film never begun', _film(0), false, false, none, start, null),
        ('a film left halfway', _film(40), false, false, none, resume, null),
        (
          'a film left in its credits',
          _film(97),
          false,
          false,
          none,
          again,
          null,
        ),
        ('an episode left halfway', _episode(5), false, false, none, resume, 5),
        (
          'an episode that is over',
          _episode(5, minutes: 23),
          false,
          false,
          none,
          next,
          6,
        ),
        (
          'its next, as the player had it',
          _episode(5, minutes: 23, next: 7),
          false,
          false,
          _run(1, 9),
          next,
          7,
        ),
        (
          'a gap in the numbers',
          _episode(5, minutes: 23),
          false,
          false,
          KnownRun(episodes: [..._run(1, 5).episodes, ..._run(8, 9).episodes]),
          next,
          8,
        ),
        (
          'the last episode',
          _episode(11, minutes: 24, finale: true),
          false,
          false,
          none,
          again,
          null,
        ),
        (
          'the last episode, and still the last',
          _episode(11, minutes: 24, finale: true),
          false,
          false,
          _run(1, 11),
          again,
          1,
        ),
        (
          'the last episode, until one more came',
          _episode(11, minutes: 24, finale: true),
          false,
          false,
          _run(1, 12),
          next,
          12,
        ),
        (
          'one more came, heard from a follow',
          _episode(11, minutes: 24, finale: true),
          false,
          false,
          const KnownRun(newest: 12),
          next,
          12,
        ),
        (
          'one more came, past the loaded part',
          _episode(100, minutes: 24, finale: true),
          false,
          false,
          _run(1, 100, total: 101),
          next,
          101,
        ),
        (
          'the last episode left halfway',
          _episode(11, finale: true),
          false,
          false,
          none,
          resume,
          11,
        ),
        (
          'a chapter left halfway',
          _chapter(34, page: 9),
          true,
          false,
          none,
          resume,
          34,
        ),
        (
          'a chapter read to its end',
          _chapter(34, page: 19),
          true,
          true,
          none,
          next,
          35,
        ),
        (
          'a read chapter opened again',
          _chapter(34, page: 3),
          true,
          true,
          none,
          resume,
          34,
        ),
        (
          'its last page, not marked',
          _chapter(34, page: 20),
          true,
          false,
          none,
          resume,
          34,
        ),
        (
          'the last chapter',
          _chapter(34, page: 20, finale: true),
          true,
          true,
          none,
          again,
          null,
        ),
        (
          'the last chapter, until one more came',
          _chapter(34, page: 20, finale: true),
          true,
          true,
          _run(1, 35),
          next,
          35,
        ),
      ];

  for (final (what, item, reader, read, run, kind, number) in rows) {
    test(what, () {
      final action = mainActionOf(item, reader: reader, read: read, run: run);
      expect((action.kind, action.episode), (kind, number));
      expect(action.reader, reader);
      final resumes = kind == resume;
      expect(action.progress > 0, resumes);
      expect(action.at > Duration.zero, resumes);
      expect(action.left != null, resumes && !reader);
    });
  }

  test('names the episode by its season, and a chapter by its name', () {
    MainAction of(HistoryItem item, {bool read = false}) =>
        mainActionOf(item, reader: item.mediaType != null, read: read);
    expect(of(_episode(17, place: 'S2 E5')).place, 'S2 E5');
    expect(
      of(
        _episode(17, minutes: 24, place: 'S2 E5', next: 18, nextPlace: 'S2 E6'),
      ).place,
      'S2 E6',
    );
    expect(of(_chapter(34, page: 3)).place, 'Chapter 34');
    expect(of(_chapter(34, page: 20), read: true).place, isNull);
  });

  test('where a film starts', () {
    expect(
      mainActionOf(_film(40), reader: false).at,
      const Duration(minutes: 40),
    );
    expect(mainActionOf(_film(97), reader: false).at, Duration.zero);
  });
}
