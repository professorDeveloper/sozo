// A source id saved, synced or cached by the full app gets nowhere in the App
// Store edition, and is still there for the full app afterwards.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/edition/title_address.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extractor/extractor_runner.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/core/js/provider_registry.dart';
import 'package:soplay/core/network/edition_interceptor.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/banners/data/datasources/banners_data_source.dart';
import 'package:soplay/features/banners/data/repositories/banners_repository_impl.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/data/repositories/home_repository_imp.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/get_favorites_usecase.dart';
import 'package:soplay/features/my_list/presentation/bloc/my_list_bloc.dart';
import 'package:soplay/features/my_list/presentation/bloc/my_list_event.dart';
import 'package:soplay/features/my_list/presentation/bloc/my_list_state.dart';
import 'package:soplay/features/profile/data/datasources/provider_data_source.dart';
import 'package:soplay/features/profile/data/models/provider_model.dart';
import 'package:soplay/features/profile/data/repositories/provider_repository_impl.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';
import 'package:soplay/features/tracker/data/release_feed_store.dart';
import 'package:soplay/features/tracker/domain/release_entry.dart';
import 'package:soplay/features/watch_party/domain/party_resolve_gate.dart';

import '../../features/download/offline_fakes.dart';
import 'edition_test.dart' show excludedProviders;

const _store = Edition(store: true);
const _full = Edition(store: false);

/// Fails the test if anything reaches the Sozo backend.
Dio _noServer() => Dio()
  ..interceptors.add(
    InterceptorsWrapper(
      onRequest: (o, _) => fail('asked the server: ${o.uri}'),
    ),
  );

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Js implements JsRuntimeService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Extractor implements ExtractorRunner {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Registry implements ProviderRegistry {
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Private implements PrivateListService {
  @override
  List<FavoriteEntity> getAll() => const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Favorites implements GetFavoritesUseCase {
  @override
  Future<Result<List<FavoriteEntity>>> call() async => Success([
    for (final p in ['vidapi', 'jf:home', 'cs:Films', 'cat:tmdb'])
      FavoriteEntity(provider: p, contentUrl: p, title: p, thumbnail: ''),
  ]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The backend's list, with everything it could ever put there.
class _ServerList implements ProviderDataSource {
  int asked = 0;

  @override
  Future<List<ProviderModel>> getProviders() async {
    asked++;
    return [
      for (final id in [...excludedProviders, 'jf:planted'])
        ProviderModel.fromJson({'id': id, 'name': id}),
    ];
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

ProviderEntity _provider(String id) => ProviderEntity(
  id: id,
  name: id,
  image: '',
  url: '',
  description: '',
  domains: const [],
);

ProviderManager _manager(HiveService hive, Edition edition) => ProviderManager(
  detailDataSource: DetailDataSource(dio: _noServer()),
  homeDataSource: HomeDataSource(dio: _noServer()),
  searchDataSource: SearchDataSource(dio: _noServer()),
  extractor: _Extractor(),
  hiveService: hive,
  edition: edition,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Box settings;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sozo_edition_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.authBox);
    await Hive.openBox(AppConstants.historyBox);
    settings = await Hive.openBox(AppConstants.settingsBox);
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  group('the source picked in another build', () {
    test('is not used, and not forgotten', () async {
      final full = HiveService(edition: _full);
      await full.saveCurrentProvider('cs:Films');
      await full.rememberProviderForMode('video', 'cs:Films');

      final store = HiveService(edition: _store);
      expect(store.getCurrentProvider(), 'cat:tmdb');
      expect(store.pickedProvider, isEmpty);
      expect(store.providerForMode('video'), isNull);

      expect(full.getCurrentProvider(), 'cs:Films');
      expect(full.providerForMode('video'), 'cs:Films');
    });

    test('nothing picked at all', () {
      expect(
        HiveService(edition: _full).getCurrentProvider(),
        AppConstants.defaultProviderId,
      );
      expect(HiveService(edition: _store).getCurrentProvider(), 'cat:tmdb');
    });
  });

  group('the provider list', () {
    late HiveService hive;
    late _ServerList server;

    ProviderBloc bloc(Edition edition) => ProviderBloc(
      useCase: GetProvidersUseCase(
        ProviderRepositoryImpl(server, hive, edition: edition),
      ),
      hiveService: hive,
      providerManager: _manager(hive, edition),
      providerRegistry: _Registry(),
      edition: edition,
    );

    Future<ProviderLoaded> loaded(ProviderBloc bloc) async {
      addTearDown(bloc.close);
      bloc.add(const ProviderLoad());
      return await bloc.stream.firstWhere((s) => s is ProviderLoaded)
          as ProviderLoaded;
    }

    setUp(() => server = _ServerList());

    test('the server is not asked for sources', () async {
      hive = HiveService(edition: _store);
      final state = await loaded(bloc(_store));
      expect(server.asked, 0);
      expect(state.providers, isEmpty);
      expect(state.currentProviderId, 'cat:tmdb');
      // Unsaved, so the Internet Archive takes over once it is in the list.
      expect(hive.pickedProvider, isEmpty);
    });

    test('a saved source, and picking one by id, change nothing', () async {
      await settings.put(AppConstants.currentProviderKey, 'vidapi');
      hive = HiveService(edition: _store);
      final b = bloc(_store);
      await loaded(b);
      for (final id in excludedProviders) {
        b.add(ProviderSelect(id));
      }
      b.add(const ProviderSelect('cat:anilist'));
      final state =
          await b.stream.firstWhere(
                (s) => s is ProviderLoaded && s.currentProviderId != 'cat:tmdb',
              )
              as ProviderLoaded;
      expect(state.currentProviderId, 'cat:anilist');
      expect(hive.getCurrentProvider(), 'cat:anilist');
    });

    test('the full app lists what the server sends', () async {
      hive = HiveService(edition: _full);
      final state = await loaded(bloc(_full));
      expect(server.asked, 1);
      expect([for (final p in state.providers) p.id], contains('vidapi'));
    });

    test('the manager keeps no other source and finds none by id', () {
      hive = HiveService(edition: _store);
      final all = [
        for (final id in [...excludedProviders, 'jf:home', 'ia:archive'])
          _provider(id),
      ];
      final store = _manager(hive, _store)..updateProviders(all);
      expect(
        [for (final p in store.providers) p.id],
        ['jf:home', 'ia:archive'],
      );
      for (final id in excludedProviders) {
        expect(store.getProvider(id), isNull, reason: id);
      }
      final full = _manager(hive, _full)..updateProviders(all);
      expect(full.providers, hasLength(all.length));
    });
  });

  test('home, titles, episodes, streams and search by a saved id', () async {
    final hive = HiveService(edition: _store);
    final detail = DetailRepositoryImpl(
      DetailDataSource(dio: _noServer()),
      hive: hive,
      mangayomi: _Mangayomi(),
      edition: _store,
    );
    final home = HomeRepositoryImp(
      HomeDataSource(dio: _noServer()),
      hive: hive,
      mangayomi: _Mangayomi(),
      edition: _store,
    );
    final search = CrossSearchEngine(
      jsRuntime: _Js(),
      dataSource: SearchDataSource(dio: _noServer()),
      mangayomi: _Mangayomi(),
      edition: _store,
    );
    for (final id in excludedProviders) {
      expect(await detail.getDetail('u', provider: id), isA<Failure>());
      expect(await detail.getEpisodes('u', provider: id), isA<Failure>());
      expect(await detail.resolveMedia(ref: 'r', provider: id), isA<Failure>());
      expect(
        await home.loadViewAll(key: 'k', slug: 's', provider: id),
        isA<Failure>(),
      );
      final found = await search.searchProvider(
        ProviderRef(
          id: id,
          name: id,
          image: '',
          kind: ProviderRef.kindOf(id, scopesAll: false),
        ),
        'film',
      );
      expect(found.items, isEmpty, reason: id);
    }
  });

  test('a title of a lawful source this build has no reader for', () async {
    final detail = DetailRepositoryImpl(
      DetailDataSource(
        dio: Dio()..interceptors.add(EditionInterceptor(edition: _store)),
      ),
      hive: HiveService(edition: _store),
      mangayomi: _Mangayomi(),
      edition: _store,
    );
    for (final id in ['ia:archive', 'local']) {
      for (final result in <Result<Object>>[
        await detail.getDetail('u', provider: id),
        await detail.getEpisodes('u', provider: id),
        await detail.resolveMedia(ref: 'r', provider: id),
      ]) {
        expect(
          '${(result as Failure).error}',
          'Exception: edition.unavailable',
          reason: id,
        );
      }
    }
  });

  test('a pause between downloads set in the full app', () async {
    await HiveService(edition: _full).setDownloadCooldownSeconds(60);
    expect(HiveService(edition: _full).downloadCooldownSeconds, 60);
    expect(HiveService(edition: _store).downloadCooldownSeconds, 0);
  });

  test('a catalogue title linked to a source of the full app', () async {
    final hive = HiveService(edition: _full);
    CatalogueResolver resolver(Edition edition) => CatalogueResolver(
      finder: ({required title, required candidates, year, onOutcome}) =>
          const Stream.empty(),
      hive: hive,
      providers: () async => const [],
      edition: edition,
    );
    for (final (provider, stays) in [('cs:Films', false), ('jf:home', true)]) {
      await resolver(_full).choose(
        'cat:tmdb',
        'u',
        CatalogueLink(
          providerId: provider,
          providerName: provider,
          contentUrl: 'x',
        ),
      );
      expect(resolver(_full).remembered('cat:tmdb', 'u'), isNotNull);
      expect(
        resolver(_store).remembered('cat:tmdb', 'u') != null,
        stays,
        reason: provider,
      );
    }
  });

  group('saved rows', () {
    test('history', () async {
      final history = HistoryService();
      for (final p in ['cs:Films', 'jf:home', 'vidapi', 'local']) {
        await history.save(
          HistoryItem(contentUrl: p, provider: p, title: p, watchedAt: 1),
        );
      }
      expect(
        {for (final i in history.visible(edition: _store)) i.provider},
        {'jf:home', 'local'},
      );
      expect(history.visible(edition: _full), hasLength(4));
      expect(history.getAll(), hasLength(4));
    });

    test('my list', () async {
      Future<List<String>> shown(Edition edition) async {
        final bloc = MyListBloc(
          useCase: _Favorites(),
          private: _Private(),
          edition: edition,
        )..add(const MyListLoad());
        addTearDown(bloc.close);
        final state =
            await bloc.stream.firstWhere((s) => s is MyListLoaded)
                as MyListLoaded;
        return [for (final i in state.items) i.provider];
      }

      expect(await shown(_store), ['jf:home', 'cat:tmdb']);
      expect(await shown(_full), hasLength(4));
    });

    test('downloads', () {
      final rows = MemoryDownloads([
        episode(1),
        episode(2, contentUrl: 'jf', provider: 'jf:home'),
      ]);
      final store = GetDownloadsUseCase(rows, edition: _store);
      expect([for (final d in store()) d.provider], ['jf:home']);
      expect(store.completedOf('https://old.test/show'), isEmpty);
      final full = GetDownloadsUseCase(rows, edition: _full);
      expect(full(), hasLength(2));
    });

    test('new releases, which writing must not drop', () async {
      ReleaseEntry entry(String provider) => ReleaseEntry(
        provider: provider,
        contentUrl: provider,
        title: provider,
        thumbnail: '',
        mode: 'video',
        episode: 1,
        fromEpisode: 1,
        at: DateTime(2026).millisecondsSinceEpoch,
      );
      DateTime now() => DateTime(2026, 1, 2);
      final full = ReleaseFeedStore(now: now, edition: _full);
      final store = ReleaseFeedStore(now: now, edition: _store);
      await full.add(entry('cs:Films'));
      await store.add(entry('jf:home'));
      await store.add(entry('ia:archive'));
      await store.dismiss(entry('ia:archive').key);
      await store.markAllSeen();
      expect([for (final e in store.entries()) e.provider], ['jf:home']);
      expect(
        {for (final e in full.entries()) e.provider},
        {'cs:Films', 'jf:home'},
      );
    });
  });

  test('banners', () async {
    final result = await BannersRepositoryImpl(
      BannersDataSource(dio: _noServer()),
      edition: _store,
    ).list('home');
    expect((result as Success).value, isEmpty);
  });

  test('a watch party on a source that is not here', () async {
    final no = await PartyResolveGate.canResolve('vidapi', edition: _store);
    expect((no.ok, no.reason, no.installTarget), (false, 'not_here', null));
    for (final id in ['jf:home', 'cat:tmdb', '']) {
      expect(
        (await PartyResolveGate.canResolve(id, edition: _store)).ok,
        isTrue,
      );
    }
    expect(
      (await PartyResolveGate.canResolve('vidapi', edition: _full)).ok,
      isTrue,
    );
  });

  group('addresses of a title', () {
    DetailEntity title(String url, {int? tmdbId, bool serial = false}) =>
        DetailEntity(
          provider: 'cat:tmdb',
          contentId: '1',
          contentUrl: url,
          title: 't',
          description: '',
          thumbnail: '',
          year: 2020,
          duration: null,
          country: null,
          director: null,
          genres: const [],
          cast: const [],
          likes: 0,
          dislikes: 0,
          isSerial: serial,
          isFavorited: false,
          screenshots: const [],
          related: const [],
          tmdbId: tmdbId,
        );

    test('shared as its own public page, or not at all', () {
      String? link(String url) =>
          titleShareLink(contentUrl: url, provider: 'p', edition: _store);
      expect(
        link('https://www.themoviedb.org/movie/10378'),
        'https://www.themoviedb.org/movie/10378',
      );
      expect(link('https://archive.org/details/x'), isNotNull);
      expect(link('http://192.168.1.5:8096/Items/1'), isNull);
      expect(link('https://source.test/film'), isNull);
      expect(link('https://archive.org.evil.test/x'), isNull);
      expect(
        titleShareLink(contentUrl: 'u', provider: 'p', edition: _full),
        'https://sozo.azamov.me/detail?url=u&provider=p',
      );
    });

    test('where to watch it', () {
      expect(
        whereToWatch(title('u', tmdbId: 10378), country: 'uz').toString(),
        'https://www.themoviedb.org/movie/10378/watch?locale=UZ',
      );
      expect(
        whereToWatch(
          title('u', tmdbId: 5, serial: true),
          country: '',
        ).toString(),
        startsWith('https://www.themoviedb.org/tv/5/watch'),
      );
      expect(
        whereToWatch(
          title('https://anilist.co/anime/1'),
          country: 'uz',
        ).toString(),
        'https://anilist.co/anime/1',
      );
      expect(whereToWatch(title('https://x.test/1'), country: 'uz'), isNull);
    });
  });

  test('the full app keeps the list of the server for offline use', () async {
    final hive = HiveService(edition: _full);
    final repository = ProviderRepositoryImpl(
      _ServerList(),
      hive,
      edition: _full,
    );
    await repository.getProviders();
    expect(jsonEncode(hive.getCachedProviders()), contains('vidapi'));

    // An update from that app to this one finds the cache and leaves it.
    final store = ProviderRepositoryImpl(_ServerList(), hive, edition: _store);
    final snapshot = await store.getProviders();
    expect((snapshot as Success).value.providers, isEmpty);
  });
}
