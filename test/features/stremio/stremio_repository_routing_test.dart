import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/data/repositories/home_repository_imp.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/data/repositories/search_repository_imp.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/sources/domain/source_ecosystem.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';

import 'stremio_fakes.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'st:films';
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Fails the test if anything reaches the Sozo backend.
Dio _noBackend() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, _) => fail('st: must not call the backend: ${o.path}'),
    ),
  );

void main() {
  late FakeAddons web;
  late StremioBridge bridge;

  setUp(() async {
    final film = {'id': 'x1', 'type': 'movie', 'name': 'Big Buck Bunny'};
    web = FakeAddons({
      'films.example/catalog/movie/top.json': {
        'metas': [film],
      },
      'films.example/catalog/movie/top/genre=Drama.json': {
        'metas': [film],
      },
      'films.example/catalog/movie/top/search=bunny.json': {
        'metas': [film],
      },
      'films.example/meta/movie/x1.json': {'meta': film},
      'films.example/stream/movie/x1.json': {
        'streams': [
          {
            'name': '1080p',
            'url': 'https://v.example/bbb.mp4',
            'behaviorHints': {
              'proxyHeaders': {
                'request': {'Referer': 'https://v.example/'},
              },
            },
          },
        ],
      },
      'films.example/stream/movie/x2.json': {
        'streams': [
          {'name': 'Shop', 'externalUrl': 'https://shop.example/x2'},
        ],
      },
    });
    bridge = StremioBridge(
      client: fakeClient(web),
      store: await storeWith([
        addonAt(
          'https://films.example/manifest.json',
          manifestJson(
            id: 'films',
            catalogs: [
              catalogJson(
                'movie',
                'top',
                name: 'Popular',
                extra: [
                  {'name': 'search'},
                  {
                    'name': 'genre',
                    'options': ['Drama'],
                  },
                ],
              ),
            ],
          ),
        ),
      ]),
      label: (k) => k,
    );
  });

  HomeRepositoryImp home() => HomeRepositoryImp(
    HomeDataSource(dio: _noBackend()),
    hive: _Hive(),
    mangayomi: _Mangayomi(),
    stremio: bridge,
  );

  DetailRepositoryImpl detail() => DetailRepositoryImpl(
    DetailDataSource(dio: _noBackend()),
    hive: _Hive(),
    mangayomi: _Mangayomi(),
    stremio: bridge,
  );

  test('home, a list and a genre come from the addon', () async {
    final page = await home().loadHome();
    expect((page as Success).value.sections.single.label, 'Popular');
    final list = await home().loadViewAll(key: 'st', slug: 'cat:movie/top');
    expect((list as Success).value.items.single.title, 'Big Buck Bunny');
    final genre = await home().loadViewAll(key: 'genre', slug: 'Drama');
    expect((genre as Success).value.items.single.title, 'Big Buck Bunny');
  });

  test('a list that fails says why', () async {
    web.routes['films.example/catalog/movie/top.json'] = 503;
    final list = await home().loadViewAll(key: 'st', slug: 'cat:movie/top');
    expect(
      (list as Failure).error.toString(),
      contains('stremio.error_server (503)'),
    );
  });

  test('search asks the addon', () async {
    final repo = SearchRepositoryImp(
      dataSource: SearchDataSource(dio: _noBackend()),
      hive: _Hive(),
      mangayomi: _Mangayomi(),
      stremio: bridge,
    );
    final found = await repo.searchMovies('bunny');
    expect((found as Success).value.items.single.provider, 'st:films');
  });

  test('detail, episodes and media resolve on the device', () async {
    final d = await detail().getDetail('movie/x1');
    expect((d as Success).value.title, 'Big Buck Bunny');
    final episodes = await detail().getEpisodes('movie/x1');
    expect((episodes as Success).value.episodes.single.mediaRef, 'movie/x1');
    final media = await detail().resolveMedia(
      ref: 'movie/x1',
      provider: 'st:films',
    );
    final value = (media as Success).value;
    expect(value.videoUrl, 'https://v.example/bbb.mp4');
    expect(value.videoSources.single.headers, {
      'Referer': 'https://v.example/',
    });
  });

  test('a title sold elsewhere fails with the places that have it', () async {
    final media = await detail().resolveMedia(
      ref: 'movie/x2',
      provider: 'st:films',
    );
    final error = (media as Failure).error;
    expect(error, isA<ExternalLinksException>());
    expect((error as ExternalLinksException).links.single.label, 'Shop');
  });

  test('the prefix is its own kind everywhere', () {
    expect(
      ProviderRef.kindOf('st:films', scopesAll: false),
      ProviderKind.channel,
    );
    expect(SourceEcosystem.of('st:films'), SourceEcosystem.stremio);
    expect('st:films'.contentMode, ContentMode.video);
  });
}
