import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/subtitles/subtitle_translation_service.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/data/repositories/home_repository_imp.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/data/repositories/search_repository_imp.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';
import 'package:soplay/features/sources/data/source_browse_repository.dart';
import 'package:soplay/features/sources/domain/source_ecosystem.dart';
import 'package:soplay/features/sources/domain/source_verdict_policy.dart';
import 'package:soplay/features/tracker/data/release_worker.dart';
import 'package:soplay/features/tracker/domain/follow_coverage.dart';

import 'archive_fakes.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => ArchiveBridge.providerId;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Js implements JsRuntimeService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      fail('ia: must not reach the JS runtime');
}

class _Health implements SourceHealthStore {
  @override
  Duration budgetFor(
    String id,
    Duration base, {
    bool deliberate = false,
    String? key,
  }) => base;
  @override
  Future<void> record(
    String providerId, {
    required bool succeeded,
    required Duration elapsed,
    required Duration budget,
    Duration? honestBudget,
  }) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fails the test if anything reaches the Sozo backend.
Dio _noBackend() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, _) => fail('ia: must not call the backend: ${o.path}'),
    ),
  );

T _ok<T>(Result<T> result) => (result as Success<T>).value;

void main() {
  late FakeArchive web;
  late ArchiveBridge bridge;

  setUp(() {
    web = FakeArchive(
      searches: {'collection:': fixture('search')},
      items: {'Tih-Minh': fixture('serial'), 'RTTLD01': fixture('disc')},
    );
    bridge = bridgeOf(web);
  });

  HomeRepositoryImp home() => HomeRepositoryImp(
    HomeDataSource(dio: _noBackend()),
    hive: _Hive(),
    mangayomi: _Mangayomi(),
    archive: bridge,
  );

  SearchRepositoryImp search() => SearchRepositoryImp(
    dataSource: SearchDataSource(dio: _noBackend()),
    hive: _Hive(),
    mangayomi: _Mangayomi(),
    archive: bridge,
  );

  DetailRepositoryImpl detail() => DetailRepositoryImpl(
    DetailDataSource(dio: _noBackend()),
    hive: _Hive(),
    mangayomi: _Mangayomi(),
    archive: bridge,
  );

  test('home, a list, a genre and the genres come from the Archive', () async {
    final page = _ok(await home().loadHome());
    expect(page.banner, isNotEmpty);
    expect(page.sections.first.label, 'archive.most_watched');
    expect(page.sections.first.items.first.year, 1925);

    final all = page.sections.first.viewAll;
    final list = _ok(await home().loadViewAll(key: all.type, slug: all.slug));
    expect(list.items.first.title, 'The Phantom of the Opera');
    expect(list.totalPages, 8);

    final genres = _ok(await home().loadGenres());
    expect(genres.map((g) => g.slug), contains('western'));
    final genre = await home().loadViewAll(key: 'genre', slug: 'western');
    expect(_ok(genre).items, isNotEmpty);
  });

  test('a list that fails says why', () async {
    web.searches = {'collection:': 503};
    final list = await home().loadViewAll(key: 'ia', slug: 'silent');
    expect((list as Failure).error.toString(), contains('archive.error_busy'));
    final page = await home().loadHome();
    expect(
      (page as Failure).error.toString(),
      contains('Internet Archive: archive.error_busy'),
    );
  });

  test('search, its genres and a genre ask the Archive', () async {
    final found = _ok(await search().searchMovies('phantom'));
    expect(found.items.first.provider, 'ia:archive');
    expect(_ok(await search().getGenres()).map((g) => g.slug), contains('war'));
    expect(_ok(await search().getMoviesByGenre('war')).items, isNotEmpty);
  });

  test('a search over all sources asks it too', () async {
    final engine = CrossSearchEngine(
      jsRuntime: _Js(),
      dataSource: SearchDataSource(dio: _noBackend()),
      mangayomi: _Mangayomi(),
      archive: bridge,
      health: _Health(),
    );
    const ref = ProviderRef(
      id: 'ia:archive',
      name: 'Internet Archive',
      kind: ProviderKind.channel,
    );
    final byTitle = await engine.searchProvider(ref, 'phantom');
    expect(byTitle.items.first.title, 'The Phantom of the Opera');
    final byMaker = await engine.searchProvider(ref, 'lon chaney');
    expect(
      byMaker.items,
      isNotEmpty,
      reason: 'found by who is in it, so no title has those words',
    );
  });

  test('detail, episodes and media resolve on the device', () async {
    const url = 'https://archive.org/details/Tih-Minh';
    final d = _ok(await detail().getDetail(url));
    expect(d.title, 'Tih-Minh');
    expect(d.year, 1918);
    expect(d.isSerial, isTrue);

    final episodes = _ok(await detail().getEpisodes(url)).episodes;
    expect(episodes, hasLength(7));

    final media = _ok(
      await detail().resolveMedia(
        ref: episodes[1].mediaRef,
        provider: 'ia:archive',
      ),
    );
    expect(
      media.videoUrl,
      'https://archive.org/download/Tih-Minh/Tih-Minh.02.mp4',
    );
    expect(media.videoSources.single.height, 480);
  });

  test('a title that is not shown fails with the reason', () async {
    web.items = {'New': fixture('titled_chapters')};
    final d = await detail().getDetail('https://archive.org/details/New');
    expect(
      (d as Failure).error.toString(),
      contains('archive.error_not_offered'),
    );
    final media = await detail().resolveMedia(
      ref: 'New',
      provider: 'ia:archive',
    );
    expect(
      (media as Failure).error.toString(),
      contains('archive.error_not_offered'),
    );
  });

  test(
    'the Sources screen browses it, and checks it with one request',
    () async {
      final browse = SourceBrowseRepository(
        dio: _noBackend(),
        bridge: _Mangayomi(),
        archive: bridge,
      );
      expect((await browse.probe('ia:archive')).sections, hasLength(1));
      expect(web.asked, hasLength(1));
      expect((await browse.load('ia:archive')).sections.length, greaterThan(1));

      web.searches = {'collection:': 500};
      final down = SourceBrowseRepository(
        dio: _noBackend(),
        bridge: _Mangayomi(),
        archive: bridgeOf(web),
      );
      await expectLater(
        down.probe('ia:archive'),
        throwsA(
          isA<SourceBrowseException>().having(
            (e) => e.message,
            'message',
            'Internet Archive: archive.error_server',
          ),
        ),
      );
    },
  );

  test('the prefix is its own kind everywhere', () async {
    const id = ArchiveBridge.providerId;
    expect(id, 'ia:archive');
    expect(ProviderRef.kindOf(id, scopesAll: true), ProviderKind.channel);
    expect(SourceEcosystem.of(id), SourceEcosystem.archive);
    expect(runsOnDevice(id), isTrue);
    expect(id.contentMode, ContentMode.video);
    expect(FollowCoverage.isExtension(id), isTrue);
    expect(await HeadlessEpisodeProbe().newest(id, 'x'), isNull);
    // The files are public, so their address may name them to the server.
    expect(subtitleDocKey(id, 'https://a/b.srt'), 'https://a/b.srt');
  });
}
