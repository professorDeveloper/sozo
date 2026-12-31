import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';
import 'package:soplay/features/tonight/domain/tonight_picker.dart';

final _now = DateTime(2026, 12, 30, 21);

MovieEntity _movie(
  String title, {
  String? url,
  String provider = 'src',
  double? rating,
  int? year,
  String? thumbnail,
  List<String> alt = const [],
}) => MovieEntity(
  externalId: '',
  title: title,
  description: '',
  slug: '',
  url: url ?? 'https://$provider/$title',
  provider: provider,
  thumbnail: thumbnail,
  year: year,
  rating: rating,
  qualities: null,
  category: '',
  altTitles: alt,
);

TonightCandidate _saved(
  String title, {
  String? url,
  String provider = 'src',
  Set<String>? genres,
  TonightKind? kind,
  Set<String> alsoAt = const {},
  DateTime? since,
}) => TonightCandidate(
  movie: _movie(title, url: url, provider: provider),
  reason: SavedReason(since: since),
  genres: genres,
  kind: kind,
  alsoAt: alsoAt,
);

TonightCandidate _stopped(String title, {int daysAgo = 10}) => TonightCandidate(
  movie: _movie(title),
  kind: TonightKind.series,
  reason: StoppedReason(
    ContinueEntry(
      HistoryItem(
        contentUrl: 'https://src/$title',
        provider: 'src',
        title: title,
        isSerial: true,
        episodeNumber: 5,
        positionMs: 10,
        durationMs: 100,
        watchedAt: _now
            .subtract(Duration(days: daysAgo))
            .millisecondsSinceEpoch,
      ),
    ),
  ),
);

TonightCandidate _like(String title, {String after = 'Heat', double? rating}) =>
    TonightCandidate(
      movie: _movie(title, rating: rating),
      reason: LikeReason(after),
    );

TonightCandidate _device(String title, {String provider = 'src'}) =>
    TonightCandidate(
      movie: _movie(title, provider: provider),
      reason: const OnDeviceReason(),
      onDevice: true,
    );

TonightCandidate _rail(
  String title, {
  String rail = 'Popular',
  double? rating,
  Set<String>? genres,
  String provider = 'src',
  String? url,
  bool adult = false,
  TonightKind? kind,
  int? year,
  List<String> alt = const [],
}) => TonightCandidate(
  movie: _movie(
    title,
    rating: rating,
    provider: provider,
    url: url,
    year: year,
    alt: alt,
  ),
  reason: RailReason(rail),
  genres: genres,
  adult: adult,
  kind: kind,
);

TonightCandidate _genre(String title, String genre, {double? rating}) =>
    TonightCandidate(
      movie: _movie(title, rating: rating),
      reason: GenreReason(genre),
      genres: {genre},
    );

TonightPicker _picker({
  int seed = 1,
  TonightMood? mood,
  TonightKind? kind,
  TonightTitles? watched,
  TonightTitles? dropped,
  TonightTitles? private,
  Map<String, DateTime> passed = const {},
  bool hideAdult = true,
  bool kids = false,
  bool offline = false,
  bool unsureOfMood = false,
  bool Function(String)? plays,
}) => TonightPicker(
  now: _now,
  seed: seed,
  mood: mood,
  kind: kind,
  watched: watched,
  dropped: dropped,
  private: private,
  passed: passed,
  hideAdult: hideAdult,
  kids: kids,
  offline: offline,
  unsureOfMood: unsureOfMood,
  plays: plays,
);

List<String> _titles(Iterable<TonightCandidate> picked) => [
  for (final title in picked) title.movie.title,
];

void main() {
  test('nothing in, nothing out', () {
    expect(_picker().pick(const []), isEmpty);
    expect(
      _picker().pick([_saved('', url: ''), _saved('No address', url: '')]),
      isEmpty,
    );
  });

  group('never suggests', () {
    test('what was watched, by address or by name from another source', () {
      final picker = _picker(
        watched: TonightTitles(urls: ['https://src/Heat'], titles: ['Дюна']),
      );
      expect(
        _titles(
          picker.pick([
            _saved('Heat'),
            _rail('Дюна (2021)', provider: 'other'),
            _rail('Alien'),
          ]),
        ),
        ['Alien'],
      );
    });

    test('what was dropped', () {
      final picker = _picker(dropped: TonightTitles(titles: ['Lost']));
      expect(_titles(picker.pick([_stopped('Lost'), _rail('Alien')])), [
        'Alien',
      ]);
    });

    test('a private title, nor the same one under its other names', () {
      final picker = _picker(
        private: TonightTitles(
          titles: ['Otome Kaijuu'],
          at: (url) => url == 'https://alias/1',
        ),
      );
      expect(
        _titles(
          picker.pick([
            _rail('Kaiju Girl', alt: ['Otome Kaijuu']),
            // Only the row above ties this name to the private one.
            _rail('Kaiju Girl', provider: 'other'),
            _saved('Something', url: 'https://alias/1'),
            _rail('Alien'),
          ]),
        ),
        ['Alien'],
      );
    });

    test('anything because of a finished title that is private', () {
      final picker = _picker(private: TonightTitles(titles: ['Heat']));
      expect(
        _titles(picker.pick([_like('Ronin'), _like('Up', after: 'Cars')])),
        ['Up'],
      );
    });

    test('adult sources and genres while 18+ is hidden', () {
      final titles = [
        _rail('Adult source', adult: true),
        _rail('Adult genre', genres: {'Hentai'}),
        _saved('Learnt later', genres: {'Ecchi', 'Comedy'}),
        _rail('Alien'),
      ];
      expect(_titles(_picker().pick(titles)), ['Alien']);
      expect(_picker(hideAdult: false).pick(titles), hasLength(4));
    });

    test('what a source that is down has, unless it is on the device', () {
      final picker = _picker(plays: (provider) => provider != 'down');
      expect(
        _titles(
          picker.pick([
            _saved('Saved', provider: 'down'),
            _device('Downloaded', provider: 'down'),
            _rail('Alien'),
          ]),
        ),
        ['Downloaded', 'Alien'],
      );
    });

    test('a child anything not theirs', () {
      final picker = _picker(kids: true);
      expect(
        _titles(
          picker.pick([
            _saved('Mine'),
            _device('Downloaded by a parent'),
            _like('Like what a parent finished'),
            _rail('Some row'),
            _rail('Cartoon for grown-ups', genres: {'Animation'}),
            _genre('For children', 'Family'),
          ]),
        ),
        ['Mine', 'For children'],
      );
    });
  });

  group('a title said no to', () {
    test('rests for days, then comes back', () {
      Map<String, DateTime> passed(Duration ago) => {
        'heat': _now.subtract(ago),
      };
      List<String> after(Duration ago) =>
          _titles(_picker(passed: passed(ago)).pick([_saved('Heat')]));

      expect(after(const Duration(minutes: 1)), isEmpty);
      expect(after(const Duration(days: 4)), isEmpty);
      expect(after(TonightPicker.rest), ['Heat']);
    });

    test('rests at every source it can be found at', () {
      final picker = _picker(passed: {'heat': _now});
      expect(
        picker.pick([_saved('Heat'), _rail('HEAT (1995)', provider: 'other')]),
        isEmpty,
      );
    });

    test('is not kept away for years by a clock that was wrong', () {
      final picker = _picker(
        passed: {'heat': _now.add(const Duration(days: 400))},
      );
      expect(picker.pick([_saved('Heat')]), hasLength(1));
    });
  });

  group('order', () {
    test('the person\'s own come first, one kind after another', () {
      final picked = _picker().pick([
        for (var i = 0; i < 20; i++) _rail('Rail $i', rating: 9.9),
        _saved('Saved 1'),
        _saved('Saved 2'),
        _stopped('Stopped'),
        _like('Like'),
        _device('Device'),
      ]);
      expect(
        [for (final title in picked.take(4)) title.reason.runtimeType],
        [SavedReason, StoppedReason, LikeReason, OnDeviceReason],
      );
      expect(picked.take(5).every((title) => title.reason.isOwn), isTrue);
      expect(picked.skip(5).any((title) => title.reason.isOwn), isFalse);
    });

    test('the source joins in before a long list is through', () {
      final picked = _picker().pick([
        for (var i = 0; i < 30; i++) _saved('Saved $i'),
        for (var i = 0; i < 30; i++) _rail('Rail $i'),
      ]);
      expect(
        picked.take(TonightPicker.ownFirst).every((t) => t.reason.isOwn),
        isTrue,
      );
      final next = picked.skip(TonightPicker.ownFirst).take(10);
      expect(next.where((t) => t.reason.isOwn), hasLength(5));
      expect(picked, hasLength(60));
    });

    test('what was on yesterday waits behind the rest of their own', () {
      expect(
        _titles(
          _picker().pick([
            _stopped('Yesterday', daysAgo: 1),
            _stopped('Last month', daysAgo: 30),
            _saved('Saved'),
          ]),
        ),
        ['Saved', 'Last month', 'Yesterday'],
      );
    });

    test('better rated first, and rows take turns', () {
      final picked = _picker().pick([
        for (var i = 0; i < 6; i++) _rail('A$i', rail: 'A', rating: 9),
        for (var i = 0; i < 6; i++) _rail('B$i', rail: 'B', rating: 8.8),
        _rail('Poor', rail: 'C', rating: 3),
      ]);
      expect(picked.last.movie.title, 'Poor');
      final rails = [
        for (final title in picked.take(12)) (title.reason as RailReason).rail,
      ];
      for (var i = 1; i < 10; i++) {
        expect(rails[i], isNot(rails[i - 1]), reason: '$rails');
      }
    });

    test('is the same all evening and another the next', () {
      final titles = [for (var i = 0; i < 40; i++) _saved('Saved $i')];
      final tonight = _titles(_picker(seed: 7).pick(titles));
      expect(_titles(_picker(seed: 7).pick(titles.reversed)), tonight);
      final openings = {
        for (var seed = 0; seed < 10; seed++)
          _titles(_picker(seed: seed).pick(titles)).first,
      };
      expect(openings.length, greaterThan(5));
    });

    test('offline, what plays now comes first', () {
      final titles = [_saved('Saved'), _device('Device'), _rail('Rail')];
      expect(_titles(_picker(offline: true).pick(titles)), [
        'Device',
        'Saved',
        'Rail',
      ]);
    });
  });

  group('one title from two places', () {
    test('keeps the person\'s reason and gains the facts', () {
      final since = DateTime(2026, 11);
      final picked = _picker().pick([
        _rail('Heat', rating: 8.3, year: 1995, genres: {'Crime'}),
        _saved('Heat', since: since),
      ]);
      expect(picked, hasLength(1));
      final title = picked.single;
      expect((title.reason as SavedReason).since, since);
      expect(title.movie.rating, 8.3);
      expect(title.movie.year, 1995);
      expect(title.genres, {'Crime'});
    });

    test('takes no year or score from another source\'s namesake', () {
      final title = _picker().pick([
        _saved('Heat'),
        _rail('Heat', provider: 'other', rating: 5.1, year: 1986),
      ]).single;
      expect(title.movie.rating, isNull);
      expect(title.movie.year, isNull);
    });

    test('is one by the address a catalogue title is watched under', () {
      final picked = _picker().pick([
        _saved('Тепло', url: 'https://src/heat'),
        TonightCandidate(
          movie: _movie('Heat', provider: 'cat:tmdb'),
          reason: const RailReason('Popular'),
          alsoAt: const {'https://src/heat'},
        ),
      ]);
      expect(_titles(picked), ['Тепло']);
    });
  });

  group('mood', () {
    final titles = [
      _saved('Unknown'),
      _saved('Known comedy', genres: {'Комедия'}),
      _saved('Known drama', genres: {'Drama'}),
      _genre('Page comedy', 'Comedy'),
      _rail('Rail unknown'),
    ];

    test('only what is known to fit', () {
      expect(_titles(_picker(mood: TonightMood.funny).pick(titles)), [
        'Known comedy',
        'Page comedy',
      ]);
    });

    test('their own unknown ones follow while the source is asked', () {
      final picker = _picker(mood: TonightMood.funny, unsureOfMood: true);
      expect(_titles(picker.pick(titles)), [
        'Known comedy',
        'Page comedy',
        'Unknown',
      ]);
    });
  });

  test('film or series: the other kind goes, the unknown wait', () {
    expect(
      _titles(
        _picker(kind: TonightKind.film).pick([
          _saved('Unknown'),
          _saved('Series', kind: TonightKind.series),
          _rail('Film', kind: TonightKind.film),
        ]),
      ),
      ['Film', 'Unknown'],
    );
  });

  test('keeps: a title on screen goes once it is watched or made private', () {
    final title = _saved('Heat');
    expect(_picker(passed: {'heat': _now}).keeps(title), isTrue);
    expect(
      _picker(watched: TonightTitles(titles: ['Heat'])).keeps(title),
      isFalse,
    );
    expect(
      _picker(private: TonightTitles(titles: ['Heat'])).keeps(title),
      isFalse,
    );
  });

  test('an evening lasts past midnight', () {
    final evening = tonightSeed(DateTime(2026, 12, 30, 21));
    expect(tonightSeed(DateTime(2026, 12, 31, 2)), evening);
    expect(tonightSeed(DateTime(2026, 12, 31, 20)), evening + 1);
  });

  group('words of sources', () {
    test('moods are those the genres of a source can answer', () {
      expect(TonightMood.among(['Komediya', 'boevik', 'ujas', 'sport']), [
        TonightMood.funny,
        TonightMood.action,
        TonightMood.scary,
      ]);
      expect(TonightMood.among(['Action & Adventure', 'Sci-Fi & Fantasy']), [
        TonightMood.action,
        TonightMood.wonder,
      ]);
      expect(TonightMood.among(['sport', 'music']), isEmpty);
    });

    test('a word inside another is not a genre', () {
      expect(TonightMood.heartfelt.matches(['Melodrama']), isFalse);
      expect(isAdultGenre(['Adulthood']), isFalse);
      expect(isAdultGenre(['Erotica']), isTrue);
      expect(isKidsGenre(['Animation']), isFalse);
      expect(isKidsGenre(['Kids & Family']), isTrue);
    });

    test('film or series', () {
      expect(TonightKind.of('movie'), TonightKind.film);
      expect(TonightKind.of('tv'), TonightKind.series);
      expect(TonightKind.of('TV Movie'), TonightKind.film);
      expect(TonightKind.of('trending_movies'), TonightKind.film);
      expect(TonightKind.of('Сериалы'), TonightKind.series);
      expect(TonightKind.of('Movies & Series'), isNull);
      expect(TonightKind.of('multfilm'), isNull);
      expect(TonightKind.of('anime'), isNull);
    });
  });
}
