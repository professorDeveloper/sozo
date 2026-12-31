// Which sources a catalogue title is looked for on, as the app wires it.
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/extractor/extractor_runner.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/matching/title_match.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/domain/services/alternate_source_service.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/domain/entities/providers_snapshot.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';

class _Hive implements HiveService {
  final links = <String, String>{};
  @override
  String? getCatalogueLink(String key) => links[key];
  @override
  Future<void> setCatalogueLink(String key, String? value) async =>
      value == null ? links.remove(key) : links[key] = value;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Detail implements DetailDataSource {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Home implements HomeDataSource {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Query implements SearchDataSource {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Extractor implements ExtractorRunner {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Backend implements GetProvidersUseCase {
  _Backend(this.answer);
  final Result<ProvidersSnapshot> Function() answer;
  int calls = 0;
  @override
  Future<Result<ProvidersSnapshot>> call() async {
    calls++;
    return answer();
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Search implements AlternateSourceService {
  final asked = <String>[];
  AlternateSource? answer;
  Future<void> Function()? meanwhile;

  @override
  Stream<AlternateSource> find({
    required String title,
    int? year,
    required String excludeProvider,
    String titleProvider = '',
    List<ProviderEntity>? candidates,
    SeasonEpisode? seasonEpisode,
    void Function(AlternateSearchOutcome outcome)? onOutcome,
    void Function(int answered, int total)? onProgress,
  }) async* {
    asked.addAll([for (final p in candidates!) p.id]);
    await meanwhile?.call();
    final answer = this.answer;
    if (answer != null) yield answer;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

ProviderEntity _provider(String id, {String name = '', String category = ''}) =>
    ProviderEntity(
      id: id,
      name: name.isEmpty ? id : name,
      image: '',
      url: '',
      description: '',
      domains: const [],
      category: category,
    );

void main() {
  late _Hive hive;
  late _Search search;
  late ProviderManager manager;

  setUp(() {
    hive = _Hive();
    search = _Search();
    manager = ProviderManager(
      detailDataSource: _Detail(),
      homeDataSource: _Home(),
      searchDataSource: _Query(),
      extractor: _Extractor(),
      hiveService: hive,
    );
  });

  CatalogueResolver using(GetProvidersUseCase backend) =>
      CatalogueResolver.using(search, hive, backend, manager);

  Future<CatalogueResolution> locate(
    CatalogueResolver resolver, {
    String catalogue = 'cat:anilist',
  }) => resolver.locate(
    catalogueId: catalogue,
    contentUrl: 'u',
    hint: MovieEntity.brief(title: 'Berserk', url: 'u', provider: catalogue),
  );

  _Backend down() => _Backend(() => Failure(Exception('down')));

  test('an installed reader is asked for a manga', () async {
    manager.updateProviders([
      _provider('anime1', category: 'anime'),
      _provider('mn:reader', category: 'manga'),
    ]);
    final backend = down();
    await locate(using(backend), catalogue: 'cat:anilist-manga');
    expect(search.asked, ['mn:reader']);
    expect(backend.calls, 0);
  });

  test('with the backend out of reach, only what runs here is asked', () async {
    manager.updateProviders([
      _provider('anime1', category: 'anime'),
      _provider('an:here', category: 'aniyomi'),
    ], offline: true);
    await locate(using(down()));
    expect(search.asked, ['an:here']);
  });

  test('its sources keep their names meanwhile', () {
    SourceNames.shared = SourceNames();
    manager.updateProviders([_provider('vidapi', name: 'VixSrc')]);
    manager.updateProviders([_provider('an:here')], offline: true);
    expect(sourceName('vidapi', saved: 'VidAPI'), 'VixSrc');
  });

  test('a backend that came back since is asked again', () async {
    manager.updateProviders([
      _provider('old', category: 'anime'),
      _provider('an:here', category: 'aniyomi'),
    ], offline: true);
    var fromCache = true;
    final backend = _Backend(
      () => Success(
        ProvidersSnapshot(
          providers: [_provider('anime1', category: 'anime')],
          fromCache: fromCache,
        ),
      ),
    );
    await locate(using(backend));
    expect(search.asked, ['an:here'], reason: 'a saved list proves nothing');

    search.asked.clear();
    fromCache = false;
    await locate(using(backend));
    expect(search.asked, unorderedEquals(['anime1', 'an:here']));
  });

  test('a cold start waits for the list, then takes the backend one', () {
    fakeAsync((time) {
      final backend = _Backend(
        () => Success(
          ProvidersSnapshot(
            providers: [_provider('anime1', category: 'anime')],
            fromCache: false,
          ),
        ),
      );
      locate(using(backend));
      time.elapse(const Duration(seconds: 2));
      expect(backend.calls, 0);
      time.elapse(const Duration(seconds: 2));
      expect(backend.calls, 1);
      time.elapse(const Duration(seconds: 30));
      expect(search.asked, ['anime1']);
    });
  });

  test('a list that does not load is not "no source has it"', () {
    fakeAsync((time) {
      CatalogueResolution? found;
      locate(using(down())).then((r) => found = r);
      time.elapse(const Duration(seconds: 10));
      expect(found?.miss, CatalogueMiss.sourcesUnreachable);
      expect(search.asked, isEmpty);
    });
  });

  test('a remembered source opens without waiting for any list', () async {
    hive.links['cat:anilist|u'] = const CatalogueLink(
      providerId: 'anime1',
      providerName: 'Old name',
      contentUrl: 'x',
    ).encode();
    final resolver = using(down());
    // fakeAsync would hide a wait: a real one of three seconds fails here.
    final cold = await locate(
      resolver,
    ).timeout(const Duration(milliseconds: 500));
    expect(cold.link?.providerName, 'Old name');
    expect(cold.settled, isTrue);

    manager.updateProviders([_provider('anime1', name: 'New name')]);
    expect((await locate(resolver)).link?.providerName, 'New name');
  });

  test('a source picked while the search ran wins over its find', () async {
    manager.updateProviders([_provider('anime1', category: 'anime')]);
    final resolver = using(down());
    search
      ..answer = AlternateSource(
        provider: const ProviderRef(
          id: 'anime1',
          name: 'anime1',
          kind: ProviderKind.js,
        ),
        item: MovieEntity.brief(
          title: 'Berserk',
          url: 'found',
          provider: 'anime1',
        ),
        match: TitleMatch(score: 1, confidence: TitleMatch.confidenceOf(1)),
      )
      ..meanwhile = () => resolver.choose(
        'cat:anilist',
        'u',
        const CatalogueLink(
          providerId: 'an:picked',
          providerName: 'Picked',
          contentUrl: 'picked',
        ),
      );
    final found = await locate(resolver);
    expect(found.link?.contentUrl, 'picked');
    expect(found.settled, isTrue);
    expect(resolver.remembered('cat:anilist', 'u')?.contentUrl, 'picked');
  });
}
