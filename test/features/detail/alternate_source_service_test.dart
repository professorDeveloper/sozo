import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/matching/title_match.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';
import 'package:soplay/features/detail/domain/services/alternate_source_service.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/domain/repositories/provider_repository.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';

/// Records what the engine was asked, and answers with a fixed set of rows.
///
/// The real engine reaches WebViews, a Dio client and the Mangayomi bridge, so
/// the service takes [SearchFanOut] rather than the engine itself — this is the
/// whole reason it can be tested at all.
class _FanOut implements SearchFanOut {
  _FanOut({this.rows = const []});

  final List<MovieEntity> rows;
  final List<(String, String, int)> legs = [];

  @override
  List<ProviderRef> planLegs(List<ProviderRef> set, {int limit = 60}) => set;

  @override
  Stream<ProviderSearchResult> search({
    required List<ProviderRef> set,
    required String query,
    int page = 1,
    int concurrency = 5,
    Duration perProviderTimeout = const Duration(seconds: 10),
  }) => Stream.fromIterable([
    for (final ref in set)
      ProviderSearchResult(
        provider: ref,
        items: rows,
        status: ProviderSearchStatus.ok,
      ),
  ]);

  @override
  Future<ProviderSearchResult> searchProvider(
    ProviderRef ref,
    String query, {
    int page = 1,
    Duration timeout = const Duration(seconds: 10),
    bool deliberate = false,
  }) async {
    legs.add((ref.id, query, page));
    return ProviderSearchResult(
      provider: ref,
      items: rows,
      status: ProviderSearchStatus.ok,
      page: page,
    );
  }
}

MovieEntity _movie(String title, {int? year}) => MovieEntity(
  externalId: title,
  title: title,
  description: '',
  slug: title,
  url: 'https://src/$title',
  provider: 'an:x',
  thumbnail: null,
  year: year,
  rating: null,
  qualities: null,
  category: 'anime',
);

ProviderEntity _provider(String id, {String category = 'anime'}) =>
    ProviderEntity(
  id: id,
  name: id,
  image: '',
  url: '',
  description: '',
  domains: const [],
  category: category,
);

/// Stands in for the two repositories the service never reaches in these
/// tests: every test passes its own candidate list, which is what the sheet and
/// the resolver both do in production, and none of them resolves an episode.
class _Unused implements ProviderRepository, DetailRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
    'the service reached ${invocation.memberName} unexpectedly',
  );
}

/// Every page of every source is a film with one stream.
class _Films implements DetailRepository {
  @override
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async => Success(
    PlaybackEntity(
      provider: provider ?? '',
      contentUrl: contentUrl,
      isSerial: false,
      episodes: const [],
      videoSources: const [
        VideoSourceEntity(
          quality: '480p',
          videoUrl: 'https://cdn/film.mp4',
          isDefault: true,
          accessible: true,
        ),
      ],
      playerSrc: null,
      headers: const {},
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

AlternateSourceService _service(
  _FanOut engine, {
  ConfirmAlternate? confirm,
  Set<String> hidden = const {},
}) {
  final unused = _Unused();
  return AlternateSourceService(
    engine: engine,
    providers: GetProvidersUseCase(unused),
    episodes: GetEpisodesUseCase(unused),
    confirm: confirm,
    hidden: () => hidden,
  );
}

void main() {
  group('rank', () {
    test('the screenshot: four wrong shows are no longer offered', () {
      final service = _service(_FanOut());
      const query = 'Return of the Blossoming Blade';
      for (final wrong in const [
        'Return',
        'Blade of the Immortal',
        'K: Return of Kings',
        'Aladdin The Return of Jafar (1994) Movie Hindi Dubbed Download',
        'The Lord of the Rings: The Return of the King',
      ]) {
        expect(
          service.rank([_movie(wrong)], query),
          isNull,
          reason: '"$wrong" was offered as "$query"',
        );
      }
    });

    test('the right answer is picked out of a field of wrong ones', () {
      final service = _service(_FanOut());
      final best = service.rank(const [
        'K: Return of Kings',
        'Return of the Blossoming Blade',
        'Return',
      ].map(_movie).toList(), 'Return of the Blossoming Blade');
      expect(best?.$1.title, 'Return of the Blossoming Blade');
      expect(best?.$2.confidence, TitleConfidence.exact);
    });

    test('an Uzbek listing still answers an English query', () {
      // The noise list is why this service was worth having; it moved into
      // TitleMatch with the rest of the scoring and must not have been lost.
      final service = _service(_FanOut());
      final best = service.rank([
        _movie('Naruto Shippuden (Uzbek tilida) barcha qismlar'),
      ], 'Naruto Shippuden');
      expect(best?.$2.confidence, TitleConfidence.exact);
    });

    test('a source answering with its front page yields nothing', () {
      final service = _service(_FanOut());
      expect(
        service.rank(const [
          'Solo Leveling',
          'Frieren',
          'Bleach',
        ].map(_movie).toList(), 'Return of the Blossoming Blade'),
        isNull,
      );
    });
  });

  group('find', () {
    test('a wrong-show row is dropped, a right one carries its band', () async {
      final engine = _FanOut(
        rows: [_movie('Return'), _movie('Return of the Blossoming Blade')],
      );
      final found = await _service(engine)
          .find(
            title: 'Return of the Blossoming Blade',
            excludeProvider: 'vidapi',
            titleProvider: 'vidapi',
            candidates: [_provider('an:one'), _provider('vidapi')],
          )
          .toList();
      expect(found.map((f) => f.provider.id), ['an:one']);
      expect(found.single.item.title, 'Return of the Blossoming Blade');
      expect(found.single.confidence, TitleConfidence.exact);
      expect(found.single.isTrustworthy, isTrue);
      expect(found.single.score, 1);
    });

    test('a source the viewer put away is not looked through', () async {
      final found = await _service(
        _FanOut(rows: [_movie('Bleach')]),
        hidden: {'an:two'},
      )
          .find(
            title: 'Bleach',
            excludeProvider: '',
            candidates: [_provider('an:one'), _provider('an:two')],
          )
          .toList();
      expect(found.map((f) => f.provider.id), ['an:one']);
    });

    test('a source that lists everything is shown once it can play', () async {
      final slow = Completer<bool>();
      SeasonEpisode? asked;
      final order = <String>[];
      final done =
          _service(
                _FanOut(rows: [_movie('Bleach')]),
                confirm: (s, at) {
                  asked = at;
                  return switch (s.provider.id) {
                    'st:slow' => slow.future,
                    'st:none' => Future.value(false),
                    'st:down' => Future.error(StateError('down')),
                    _ => true,
                  };
                },
              )
              .find(
                title: 'Bleach',
                excludeProvider: '',
                candidates: [
                  for (final id in ['st:slow', 'st:none', 'st:down', 'an:one'])
                    _provider(id),
                ],
                seasonEpisode: (season: 2, number: 5),
              )
              .forEach((s) => order.add(s.provider.id));
      await pumpEventQueue();
      expect(order, ['an:one'], reason: 'nothing waits for the slow one');
      expect(asked, (season: 2, number: 5));
      slow.complete(true);
      await done;
      expect(order, ['an:one', 'st:slow']);
    });
  });

  group('the year of the title', () {
    const phantom = 'The Phantom of the Opera';

    Future<AlternateSource?> find(
      List<MovieEntity> rows, {
      String title = phantom,
      int? year,
    }) async {
      final found = await _service(_FanOut(rows: rows))
          .find(
            title: title,
            year: year,
            excludeProvider: 'ia:archive',
            candidates: [_provider('vidapi')],
          )
          .toList();
      return found.singleOrNull;
    }

    test('the film of 1925 is not taken for the one of 2004', () async {
      final remake = await find([_movie(phantom, year: 2004)], year: 1925);
      expect(remake?.isTrustworthy, isFalse, reason: 'never moved to unasked');
      expect(remake?.confidence, TitleConfidence.weak, reason: 'but listed');
    });

    test('a source with both of them answers with the right one', () async {
      final found = await find([
        _movie(phantom, year: 2004),
        _movie(phantom, year: 1925),
      ], year: 1925);
      expect(found?.item.year, 1925);
      expect(found?.confidence, TitleConfidence.exact);
    });

    test('a year nobody knows changes nothing', () async {
      for (final (asked, given) in [
        (null, 2004),
        (1925, null),
        (0, 2004),
        (1925, 0),
      ]) {
        final found = await find([_movie(phantom, year: given)], year: asked);
        expect(found?.confidence, TitleConfidence.exact, reason: '$asked $given');
      }
    });

    test('a series under the year of another season stays, and its special '
        'does not take its place', () async {
      final found = await find([
        _movie('Attack on Titan', year: 2013),
        _movie('Attack on Titan OVA', year: 2023),
      ], title: 'Attack on Titan', year: 2023);
      expect(found?.item.title, 'Attack on Titan');
      expect(found?.isTrustworthy, isFalse);
    });

    test('goes along to the next source', () async {
      final unused = _Unused();
      final service = AlternateSourceService(
        engine: _FanOut(),
        providers: GetProvidersUseCase(unused),
        episodes: GetEpisodesUseCase(_Films()),
      );
      Future<int?> yearAfter(int? listed) async {
        final found = await find([_movie(phantom, year: listed)]);
        final args = await service.buildArgs(
          source: found!,
          episodeNumber: null,
          year: 1925,
        );
        return args?.year;
      }

      expect(await yearAfter(null), 1925);
      // Picked by hand from the list: that is the film being watched now.
      expect(await yearAfter(2004), 2004);
    });
  });

  group('searchOne', () {
    test('asks that one source and ranks nothing', () async {
      final engine = _FanOut(
        rows: [_movie('Bleach'), _movie('Frieren'), _movie('Return')],
      );
      final result = await _service(engine).searchOne(
        providerId: 'an:one',
        query: 'blossoming',
        candidates: [_provider('an:one'), _provider('an:two')],
      );
      // Every row the source gave, in the source's own order: the viewer typed
      // the query, so the app has no standing to tell them it missed.
      expect(result?.items.map((i) => i.title), [
        'Bleach',
        'Frieren',
        'Return',
      ]);
      expect(result?.status, ProviderSearchStatus.ok);
      expect(engine.legs, [('an:one', 'blossoming', 1)]);
    });

    test('a source that is not installed is null, not an empty result', () async {
      final engine = _FanOut();
      final result = await _service(engine).searchOne(
        providerId: 'an:gone',
        query: 'anything',
        candidates: [_provider('an:one')],
      );
      expect(result, isNull);
      expect(engine.legs, isEmpty);
    });

    test('an empty query is not a request', () async {
      final engine = _FanOut();
      expect(
        await _service(engine).searchOne(
          providerId: 'an:one',
          query: '   ',
          candidates: [_provider('an:one')],
        ),
        isNull,
      );
      expect(engine.legs, isEmpty);
    });
  });

  group('a title is only offered sources that can carry its kind', () {
    test('a manga title is not offered video sources', () async {
      // The report. `category` held a content category for a backend provider
      // but an ECOSYSTEM for an extension, and the old rule waved through any
      // pair where either side was an ecosystem — with 'manga' being BOTH. So
      // for a manga title the test short-circuited to true and the sheet
      // offered every video source the app had.
      final engine = _FanOut(rows: [_movie('Berserk')]);
      final found = await _service(engine)
          .find(
            title: 'Berserk',
            excludeProvider: 'mn:one',
            titleProvider: 'mn:one',
            candidates: [
              _provider('mn:two'),
              _provider('an:anime'),
              _provider('cs:video'),
              _provider('vidapi'),
            ],
          )
          .toList();

      expect(
        found.map((f) => f.provider.id),
        ['mn:two'],
        reason: 'only the other reader source can carry a manga',
      );
    });

    test('and a video title is not offered reader sources', () async {
      final engine = _FanOut(rows: [_movie('Naruto')]);
      final found = await _service(engine)
          .find(
            title: 'Naruto',
            excludeProvider: 'vidapi',
            titleProvider: 'vidapi',
            candidates: [
              _provider('an:anime'),
              _provider('mn:reader'),
              _provider('my:reader'),
            ],
          )
          .toList();

      expect(found.map((f) => f.provider.id), ['an:anime']);
    });

    test('a novel is not offered the comic sources', () async {
      final engine = _FanOut(rows: [_movie('Overlord')]);
      final found = await _service(engine)
          .find(
            title: 'Overlord',
            excludeProvider: 'cat:anilist-novel',
            titleProvider: 'cat:anilist-novel',
            candidates: [_provider('mn:reader'), _provider('vidapi')],
          )
          .toList();

      expect(found, isEmpty);
    });

    test('an empty title provider does not filter at all', () async {
      // The catalogue resolver has already chosen its candidates by
      // ContentMode before it calls; filtering again on a provider it does not
      // have could only take away sources it deliberately put in.
      final engine = _FanOut(rows: [_movie('Anything')]);
      final found = await _service(engine)
          .find(
            title: 'Anything',
            excludeProvider: '',
            candidates: [_provider('mn:reader'), _provider('vidapi')],
          )
          .toList();

      expect(found.map((f) => f.provider.id), ['mn:reader', 'vidapi']);
    });
  });
}
