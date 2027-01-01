// The title page as a whole: what Play, a failure, a refresh and a source
// that arrives late do to what is on screen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show CheckedState;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shimmer/shimmer.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/matching/title_match.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/domain/repositories/banners_repository.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/data/title_synopsis.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/detail/domain/entities/cast_entity.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/domain/entities/related_entity.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/services/alternate_source_service.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/services/prepared_stream.dart';
import 'package:soplay/features/detail/domain/services/saved_title_mover.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/presentation/blocs/detail_bloc/detail_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/episodes_bloc/episodes_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/detail/presentation/pages/detail_page.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_circle_button.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_episode_strip.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_hero.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_panes.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_info.dart';
import 'package:soplay/features/download/domain/entities/offline_title.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/mal/data/mal_service.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/private_list/data/private_mover.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/support/data/support_models.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/release_watch.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

import '../download/offline_fakes.dart';

const _cat = 'https://anilist.co/anime/1';
const _src = 'https://src.test/frieren';
const _other = 'https://other.test/frieren';
const _link = CatalogueLink(
  providerId: 'src',
  providerName: 'Source',
  contentUrl: _src,
  catalogueId: 'cat:anilist',
);

/// CLDR puts a narrow no-break space before AM and PM; Material does not.
String _plainSpaces(String text) => text.replaceAll('\u202F', ' ');

Finder _playsFrom(String source) => find.text(source, findRichText: true);

/// Arabic is here for its direction: its words stay English.
class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    final code = locale.languageCode == 'ar' ? 'en' : locale.languageCode;
    return jsonDecode(File('assets/translations/$code.json').readAsStringSync())
        as Map<String, dynamic>;
  }
}

class _Hive implements HiveService {
  List<Map<String, dynamic>> follows = [];
  @override
  String getCurrentProvider() => 'src';
  @override
  String get dateFormatPattern => '';
  @override
  bool get isLoggedIn => false;
  @override
  bool get isIncognito => false;
  @override
  bool get askEngineOnPlay => false;
  @override
  String providerCategory(String providerId) => '';
  @override
  String getPreferredMediaLang() => 'sub';
  @override
  bool get heroTrailerAutoplay => false;
  @override
  final heroTrailerAutoplayChanged = ValueNotifier<bool>(false);
  @override
  List<Map<String, dynamic>> getFollowedRaw() => [
    for (final e in follows) {...e},
  ];
  @override
  Future<void> setFollowedRaw(List<Map<String, dynamic>> items) async =>
      follows = items;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Anilist implements AnilistService {
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Mal implements MalService {
  @override
  bool get isConnected => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Trailers implements TrailerService {
  Uri? page;
  Completer<TrailerResult?>? slow;
  @override
  Future<TrailerResult?> resolveFor(TrailerQuery query) async => slow?.future;
  @override
  Future<Uri?> pageFor(TrailerQuery query) async => page;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Banners implements BannersRepository {
  @override
  Future<Result<List<BannerItem>>> list(String placement) async =>
      const Success([]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Watch implements ReleaseWatch {
  final opened = <String>{};
  @override
  Future<void> markOpened(String contentUrl) async => opened.add(contentUrl);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Downloads implements DownloadRepository {
  @override
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

class _Lists implements UserListsRepository {
  @override
  bool contains(UserListKind kind, String contentUrl) => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Manager implements ProviderManager {
  @override
  ProviderEntity? getProvider(String id) => ProviderEntity(
    id: id,
    name: 'Other',
    image: '',
    url: '',
    description: '',
    domains: const [],
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Unused implements MyListRemoteDataSource, NotificationService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Providers extends Fake implements ProviderBloc {
  @override
  ProviderState get state =>
      ProviderLoaded(providers: const [], currentProviderId: 'src');
  @override
  Stream<ProviderState> get stream => const Stream.empty();
}

/// One other source has the title.
class _Elsewhere implements AlternateSourceService {
  int? year;
  int? episode;
  SeasonEpisode? place;
  Duration? at;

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
    this.year = year;
    yield AlternateSource(
      provider: const ProviderRef(
        id: 'other',
        name: 'Other',
        kind: ProviderKind.js,
      ),
      item: MovieEntity.brief(title: title, url: _other, provider: 'other'),
      match: TitleMatch.of(query: title, candidate: title),
    );
    onOutcome?.call(const AlternateSearchOutcome(asked: 1));
  }

  @override
  Future<PlayerArgs?> buildArgs({
    required AlternateSource source,
    required int? episodeNumber,
    int? year,
    SeasonEpisode? seasonEpisode,
    Duration resumeAt = Duration.zero,
  }) async {
    episode = episodeNumber;
    place = seasonEpisode;
    at = resumeAt;
    return PlayerArgs(
      title: source.item.title,
      provider: source.provider.id,
      contentUrl: source.item.url,
      headers: const {},
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Api implements AnilistApi {
  int calls = 0;
  bool up = true;
  String? status;
  AnilistAiring? airing;
  @override
  Future<AnilistMediaDetail?> mediaDetail(int id, {String? type}) async {
    calls++;
    if (!up) return null;
    return AnilistMediaDetail(
      media: AnilistMedia(
        id: id,
        type: 'ANIME',
        englishTitle: 'Frieren',
        episodes: 28,
        averageScore: 90,
        siteUrl: _cat,
        status: status,
        nextAiring: airing,
      ),
      genres: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Resolver implements CatalogueResolver {
  CatalogueLink? kept;
  CatalogueMiss miss = CatalogueMiss.notCarried;
  Completer<void>? hold;
  int searches = 0;

  @override
  CatalogueLink? remembered(String catalogueId, String contentUrl) => kept;

  @override
  Future<CatalogueResolution> locate({
    required String catalogueId,
    required String contentUrl,
    required MovieEntity? hint,
  }) async {
    expect(contentUrl, _cat);
    if (hint != null) searches++;
    await hold?.future;
    return CatalogueResolution(
      catalogue: Catalogue.fromId(catalogueId),
      link: kept,
      miss: kept == null ? miss : null,
      settled: kept != null,
    );
  }

  @override
  Future<void> choose(
    String catalogueId,
    String contentUrl,
    CatalogueLink link,
  ) async {
    expect((catalogueId, contentUrl), ('cat:anilist', _cat));
    kept = link.withCatalogue(catalogueId);
  }

  @override
  Future<void> forget(String catalogueId, String contentUrl) async =>
      kept = null;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Relations implements TitleRelations {
  List<AnilistRelation> found = const [];
  final asked = <String>[];

  @override
  List<AnilistRelation>? held(RelationsQuery query) => null;

  @override
  Future<List<AnilistRelation>> load(RelationsQuery query) async {
    asked.add(query.contentUrl);
    return found;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Synopsis implements TitleSynopsis {
  final texts = <String, String>{};
  Completer<void>? hold;

  @override
  String? held(String language, {required int tmdbId, required bool isTv}) =>
      null;

  @override
  Future<String?> load(
    String language, {
    required int tmdbId,
    required bool isTv,
  }) async {
    await hold?.future;
    return texts['$language $tmdbId'] ?? '';
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Batches implements DownloadBatchQueue {
  final added = <List<int>>[];
  final Completer<BatchProgress> result = Completer();

  @override
  final ValueNotifier<int> revision = ValueNotifier(0);

  @override
  BatchProgress? progressOf(String contentUrl) => null;

  @override
  Future<BatchProgress> add(
    DownloadTitle title,
    Iterable<BatchEntry> entries, {
    required bool reader,
  }) {
    added.add([for (final e in entries) e.episode.episode]);
    return result.future;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Source implements DetailRepository {
  String? error;
  String? episodesError;
  SourceNotice? notice;
  bool empty = false;
  bool film = false;
  String? duration;
  String title = 'Plain title';
  String description = '';
  int? tmdbId;
  List<RelatedEntity> related = const [];
  List<CastEntity> cast = const [];
  Completer<void>? loading;
  int count = 1;

  /// How long the whole run is, when [count] is only its first part.
  int? total;
  Completer<void>? resolving;
  final asked = <String>[];
  Completer<void>? hold;

  /// Holds or fails what is not the first part.
  Completer<void>? holdPart;
  bool partFails = false;

  /// Whether each list was asked past what the source's host remembers.
  final fresh = <bool>[];

  @override
  Future<Result<DetailEntity>> getDetail(
    String contentUrl, {
    String? provider,
    bool fresh = false,
  }) async {
    asked.add('detail $provider $contentUrl');
    await loading?.future;
    if (error != null) return Failure(Exception(error));
    return Success(
      DetailEntity(
        provider: provider ?? '',
        contentId: '1',
        contentUrl: contentUrl,
        title: title,
        description: description,
        tmdbId: tmdbId,
        thumbnail: null,
        year: 2024,
        duration: duration,
        country: null,
        director: null,
        genres: const ['Sci-Fi & Fantasy'],
        cast: cast,
        likes: 0,
        dislikes: 0,
        isSerial: !film,
        isFavorited: null,
        screenshots: const [],
        related: related,
      ),
    );
  }

  @override
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) async {
    asked.add('episodes $provider $contentUrl');
    this.fresh.add(fresh);
    await (page > 1 ? holdPart : hold)?.future;
    if (page > 1 && partFails) return Failure(Exception('down'));
    final failure = episodesError ?? error;
    if (failure != null) return Failure(Exception(failure));
    return Success(
      PlaybackEntity(
        provider: provider ?? '',
        contentUrl: contentUrl,
        isSerial: !film,
        episodes: [
          for (var i = 1; i <= (empty ? 0 : count); i++)
            EpisodeEntity(
              episode: (page - 1) * size + i,
              label: '${(page - 1) * size + i}',
              mediaRef: 'a${(page - 1) * size + i}',
            ),
        ],
        total: total ?? 0,
        videoSources: const [],
        playerSrc: null,
        headers: const {},
        notice: notice,
        playable: notice == null,
      ),
    );
  }

  @override
  Future<Result<MediaResolveEntity>> resolveMedia({
    required String ref,
    required String provider,
    String? lang,
  }) async {
    asked.add('resolve $provider $ref');
    await resolving?.future;
    return Failure(Exception('nothing'));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _similar = RelatedEntity(
  provider: 'src',
  externalId: '2',
  title: 'Alike',
  description: '',
  slug: '',
  contentUrl: 'https://src.test/alike',
  thumbnail: null,
  year: null,
  rating: 0,
  qualities: [],
  category: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Hive hive;
  late _Api api;
  late _Resolver resolver;
  late _Source source;
  late _Watch watch;
  late MyListLocalDataSource local;
  late FollowService follows;
  late _Elsewhere elsewhere;
  late List<EpisodesArgs> lists;
  late List<Object?> opened;
  late List<PlayerArgs> played;
  late _Trailers trailers;
  var serverWatches = false;
  var prepares = false;
  late _Relations relations;
  late _Synopsis synopsis;
  late _Batches batches;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    await getIt.reset();
    SourceNames.shared = SourceNames();
    for (final box in [
      AppConstants.settingsBox,
      AppConstants.historyBox,
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
      AppConstants.listFoldersBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    hive = _Hive();
    api = _Api();
    resolver = _Resolver();
    source = _Source();
    watch = _Watch();
    trailers = _Trailers();
    serverWatches = false;
    prepares = false;
    relations = _Relations();
    synopsis = _Synopsis();
    batches = _Batches();
    elsewhere = _Elsewhere();
    lists = [];
    opened = [];
    played = [];
    local = MyListLocalDataSource();
    follows = FollowService(
      hive: hive,
      getEpisodes: GetEpisodesUseCase(source),
      notifications: _Unused(),
    );
    final repository = MyListRepositoryImpl(_Unused(), local, hive);
    final history = HistoryService();
    final private = PrivateListService();
    final userLists = _Lists();
    getIt
      ..registerSingleton<HiveService>(hive)
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<MomentsService>(
        MomentsService(pictures: () async => Directory('no-pictures')),
      )
      ..registerSingleton<UserListsRepository>(userLists)
      ..registerSingleton<ResolveMediaUseCase>(ResolveMediaUseCase(source))
      ..registerSingleton<GetEpisodesUseCase>(GetEpisodesUseCase(source))
      ..registerSingleton<TitleRelations>(relations)
      ..registerSingleton<TitleSynopsis>(synopsis)
      ..registerSingleton<DownloadBatchQueue>(batches)
      ..registerSingleton<PreparedStream>(
        PreparedStream(
          resolve: ResolveMediaUseCase(source),
          enabled: () => prepares,
          unmetered: () async => true,
        ),
      )
      ..registerSingleton<WatchedEpisodes>(
        WatchedEpisodes(history: history, report: (_, _) async {}),
      )
      ..registerSingleton<PrivateMover>(
        PrivateMover(
          private: private,
          addFavorite: AddFavoriteUseCase(repository),
          removeFavorite: RemoveFavoriteUseCase(repository),
          history: history,
          follows: follows,
          lists: userLists,
        ),
      )
      ..registerSingleton<AnilistService>(_Anilist())
      ..registerSingleton<MalService>(_Mal())
      ..registerSingleton<TrailerService>(trailers)
      ..registerSingleton<ReleaseWatch>(watch)
      ..registerSingleton<FollowService>(follows)
      ..registerSingleton<CatalogueResolver>(resolver)
      ..registerSingleton<ProviderManager>(_Manager())
      ..registerSingleton<AlternateSourceService>(elsewhere)
      ..registerSingleton<PrivateListService>(private)
      ..registerSingleton<ListFolderStore>(ListFolderStore())
      ..registerSingleton<MyListLocalDataSource>(local)
      ..registerSingleton<AddFavoriteUseCase>(AddFavoriteUseCase(repository))
      ..registerSingleton<GetDownloadsUseCase>(
        GetDownloadsUseCase(_Downloads()),
      )
      ..registerSingleton<SavedTitleMover>(
        SavedTitleMover(
          myList: repository,
          private: private,
          follows: follows,
          lists: userLists,
          serverWatches: (_) => serverWatches,
        ),
      )
      ..registerFactory(() => BannersBloc(repository: _Banners()))
      ..registerFactory(
        () => DetailBloc(
          useCase: GetDetailUseCase(source),
          resolver: resolver,
          anilist: api,
        ),
      )
      ..registerFactory(() => EpisodesBloc(useCase: GetEpisodesUseCase(source)))
      ..registerFactory(
        () => FavoriteBloc(
          addFavorite: AddFavoriteUseCase(repository),
          removeFavorite: RemoveFavoriteUseCase(repository),
          local: local,
        ),
      );
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<GoRouter> open(
    WidgetTester tester,
    DetailArgs args, {
    Size size = const Size(390, 844),
    String language = 'en',
    bool settled = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => DetailPage(args: args),
        ),
        GoRoute(
          path: '/episodes',
          builder: (_, state) {
            lists.add(state.extra! as EpisodesArgs);
            return const Scaffold(body: Text('episode list'));
          },
        ),
        GoRoute(
          path: '/player',
          builder: (_, state) {
            played.add(state.extra! as PlayerArgs);
            return const Scaffold(body: Text('player'));
          },
        ),
        for (final path in [
          '/view-all',
          '/support/new',
          '/cross-search',
          '/login',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              opened.add(state.extra);
              return Scaffold(body: Text(path));
            },
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [Locale(language)],
        startLocale: Locale(language),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => BlocProvider<ProviderBloc>.value(
            value: _Providers(),
            child: MaterialApp.router(
              locale: context.locale,
              supportedLocales: context.supportedLocales,
              localizationsDelegates: context.localizationDelegates,
              routerConfig: router,
            ),
          ),
        ),
      ),
    );
    if (settled) await settle(tester);
    return router;
  }

  final hint = MovieEntity.brief(
    title: 'Frieren',
    url: _cat,
    provider: 'cat:anilist',
    year: 2023,
  );
  final catalogue = DetailArgs(
    contentUrl: _cat,
    provider: 'cat:anilist',
    preview: hint,
  );
  const plain = DetailArgs(contentUrl: _src, provider: 'src');

  Future<void> pull(WidgetTester tester) async {
    await tester.fling(
      find.byType(CustomScrollView).first,
      const Offset(0, 400),
      1200,
    );
    await settle(tester);
    await settle(tester);
  }

  testWidgets('a refresh leaves a catalogue title playing from its source', (
    tester,
  ) async {
    resolver.kept = _link;
    await open(tester, catalogue);
    expect(_playsFrom('Source'), findsOneWidget);

    await pull(tester);
    expect(api.calls, 2);
    expect(tester.takeException(), isNull);
    expect(_playsFrom('Source'), findsOneWidget);

    expect(source.asked, everyElement('episodes src $_src'));
    expect(source.fresh, [false, true]);
    final before = source.asked.length;
    await tester.tap(find.text('Play').first);
    await settle(tester);
    expect(source.asked, hasLength(before));
    expect(find.text('episode list'), findsOneWidget);
  });

  testWidgets('a refresh that fails keeps the page and says so', (
    tester,
  ) async {
    await open(tester, plain);
    source.error = 'The site is closed today';
    await pull(tester);
    expect(find.text('Plain title'), findsWidgets);
    expect(find.text('The site is closed today'), findsOneWidget);
  });

  testWidgets('Play that fails offers to try again, for the same episode', (
    tester,
  ) async {
    source.episodesError = 'SocketException: Failed host lookup';
    await open(tester, plain);
    await tester.tap(find.text('Play').first);
    await settle(tester);
    expect(find.text('Network error. Check your connection.'), findsOneWidget);
    expect(find.text('Find other sources'), findsOneWidget);
    expect(find.text('Solve Cloudflare'), findsNothing);

    source.episodesError = null;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(lists.single.playEpisode, 1);
  });

  testWidgets('a Play given up on does not decide what opens next', (
    tester,
  ) async {
    source.episodesError = 'down';
    await open(tester, plain);
    await tester.tap(find.text('Play').first);
    await settle(tester);
    await tester.tapAt(const Offset(195, 40));
    await settle(tester);

    source.episodesError = null;
    await tester.tap(find.text('Episodes').first);
    await settle(tester);
    expect(lists.single.playEpisode, isNull);
    expect(lists.single.resumeFromHistory, isFalse);
  });

  testWidgets('an empty episode list is not a two-second message', (
    tester,
  ) async {
    source.empty = true;
    await open(tester, plain);
    await tester.tap(find.text('Play').first);
    await settle(tester);
    expect(find.text('No episodes available'), findsOneWidget);
    expect(find.text('Find other sources'), findsOneWidget);
  });

  testWidgets('saved and followed while searching, kept when it is found', (
    tester,
  ) async {
    resolver.hold = Completer<void>();
    await open(tester, catalogue);
    await local.add(
      const FavoriteEntity(
        provider: 'cat:anilist',
        contentUrl: _cat,
        title: 'Frieren',
        thumbnail: '',
      ),
    );
    await follows.follow(
      const FollowedTitle(
        contentUrl: _cat,
        provider: 'cat:anilist',
        title: 'Frieren',
        thumbnail: '',
      ),
    );
    resolver.kept = _link;
    resolver.hold!.complete();
    await settle(tester);

    expect(local.getAll().single.contentUrl, _src);
    expect(follows.list().single.contentUrl, _src);
    expect(follows.list().single.provider, 'src');
    expect(find.byIcon(Icons.check_rounded), findsWidgets);
    expect(find.text('Following'), findsOneWidget);
    expect(watch.opened, containsAll([_cat, _src]));
  });

  testWidgets('a follow the server pushes for stays, and the bell knows it', (
    tester,
  ) async {
    serverWatches = true;
    resolver.kept = const CatalogueLink(
      providerId: 'cs:ext',
      providerName: 'Extension',
      contentUrl: _src,
      catalogueId: 'cat:anilist',
    );
    await follows.follow(
      const FollowedTitle(
        contentUrl: _cat,
        provider: 'cat:anilist',
        title: 'Frieren',
        thumbnail: '',
      ),
    );
    await open(tester, catalogue);
    expect(_playsFrom('Extension'), findsOneWidget);
    expect(follows.list().single.contentUrl, _cat);
    expect(find.text('Following'), findsOneWidget);

    await tester.tap(find.text('Following'));
    await settle(tester);
    await tester.tap(find.text('Unfollow'));
    await settle(tester);
    expect(follows.list(), isEmpty);
    expect(find.text('Follow'), findsOneWidget);
  });

  testWidgets('a trailer that does not play here is offered on YouTube', (
    tester,
  ) async {
    await open(tester, plain);
    expect(find.text('Trailer'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    trailers.page = Uri.parse('https://www.youtube.com/watch?v=x');
    await open(tester, plain);
    await settle(tester);
    expect(find.text('Trailer'), findsOneWidget);
    expect(find.byIcon(Icons.smart_display_outlined), findsOneWidget);
  });

  testWidgets('a slow one is on YouTube until it can play here', (
    tester,
  ) async {
    trailers
      ..page = Uri.parse('https://www.youtube.com/watch?v=x')
      ..slow = Completer<TrailerResult?>();
    await open(tester, plain);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(find.byIcon(Icons.smart_display_outlined), findsOneWidget);

    trailers.slow!.complete(
      const TrailerResult(
        videoId: 'x',
        title: 't',
        streamUrl: 'https://example.test/trailer.mp4',
        thumbnail: '',
      ),
    );
    await settle(tester);
    expect(find.byIcon(Icons.smart_display_outlined), findsNothing);
    expect(find.byIcon(Icons.movie_outlined), findsOneWidget);
  });

  testWidgets('no source: the page says why, and can ask again', (
    tester,
  ) async {
    resolver.miss = CatalogueMiss.sourcesUnreachable;
    await open(tester, catalogue);
    expect(find.textContaining('did not answer in time'), findsOneWidget);

    resolver.kept = _link;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.textContaining('did not answer in time'), findsNothing);
    expect(_playsFrom('Source'), findsOneWidget);
  });

  testWidgets('a page opened to play does so once', (tester) async {
    resolver.kept = _link;
    final router = await open(
      tester,
      DetailArgs(
        contentUrl: _cat,
        provider: 'cat:anilist',
        preview: hint,
        autoPlay: true,
      ),
    );
    expect(lists, hasLength(1));
    router.pop();
    await settle(tester);
    await pull(tester);
    expect(api.calls, 2);
    expect(lists, hasLength(1));
  });

  testWidgets('a page that failed still says which title it was', (
    tester,
  ) async {
    source.error = 'The site is closed today';
    await open(
      tester,
      DetailArgs(
        contentUrl: _src,
        provider: 'src',
        preview: MovieEntity.brief(title: 'Tapped', url: _src, provider: 'src'),
      ),
    );
    expect(find.text('Tapped'), findsOneWidget);
    expect(find.text('The site is closed today'), findsOneWidget);
    expect(find.text('Find other sources'), findsOneWidget);

    source.error = null;
    await tester.tap(find.text('Retry'));
    await settle(tester);
    expect(find.text('Plain title'), findsWidgets);
  });

  testWidgets('Change moves the page to the source that was picked', (
    tester,
  ) async {
    resolver.kept = _link;
    final now = DateTime.now().millisecondsSinceEpoch;
    await getIt<HistoryService>().save(
      HistoryItem(
        contentUrl: _src,
        provider: 'src',
        title: 'Frieren',
        isSerial: true,
        episodeNumber: 17,
        place: 'S2 E5',
        positionMs: 9 * 60000,
        durationMs: 24 * 60000,
        watchedAt: now,
      ),
    );
    await follows.follow(
      const FollowedTitle(
        contentUrl: _src,
        provider: 'src',
        title: 'Frieren',
        thumbnail: '',
      ),
    );
    final router = await open(tester, catalogue);
    expect(find.text('Continue · S2 · E5'), findsOneWidget);

    await tester.tap(find.text('Change'));
    await settle(tester);
    await tester.tap(
      find.byIcon(Icons.play_circle_fill_rounded),
      warnIfMissed: false,
    );
    await settle(tester);

    expect(played.single.provider, 'other');
    expect(elsewhere.episode, 17);
    expect(elsewhere.place, (season: 2, number: 5));
    expect(elsewhere.at, const Duration(minutes: 9));

    router.pop();
    await settle(tester);
    expect(_playsFrom('Other'), findsOneWidget);
    expect(_playsFrom('Source'), findsNothing);
    expect(follows.list().single.contentUrl, _other);
    expect(played, hasLength(1));
  });

  testWidgets('a source sheet that is closed changes nothing', (tester) async {
    resolver.kept = _link;
    await open(tester, catalogue);
    await tester.tap(find.text('Change'));
    await settle(tester);
    await tester.tapAt(const Offset(195, 20));
    await settle(tester);
    expect(resolver.kept?.providerId, 'src');
    expect(_playsFrom('Source'), findsOneWidget);
    expect(played, isEmpty);
  });

  testWidgets('a refresh brings the record a slow catalogue left out', (
    tester,
  ) async {
    resolver.kept = _link;
    api.up = false;
    await open(tester, catalogue);
    expect(find.text('Plain title'), findsWidgets);
    expect(find.text('About'), findsNothing);

    api.up = true;
    await pull(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Frieren'), findsWidgets);
    expect(_playsFrom('Source'), findsOneWidget);
  });

  testWidgets('a challenge can be solved from where Play failed', (
    tester,
  ) async {
    resolver.kept = const CatalogueLink(
      providerId: 'an:x',
      providerName: 'Source',
      contentUrl: _src,
    );
    source.episodesError = 'Failed to bypass Cloudflare';
    await open(tester, catalogue);
    await tester.tap(find.text('Play').first);
    await settle(tester);
    expect(find.text('Solve Cloudflare'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  Future<void> watched({
    int? episode,
    required int minutes,
    bool finale = false,
  }) => getIt<HistoryService>().save(
    HistoryItem(
      contentUrl: _src,
      provider: 'src',
      title: 'Frieren',
      isSerial: episode != null,
      episodeNumber: episode,
      positionMs: minutes * 60000,
      durationMs: 24 * 60000,
      watchedAt: DateTime.now().millisecondsSinceEpoch,
      isFinale: finale,
    ),
  );

  testWidgets('the place is on the page once the source is found', (
    tester,
  ) async {
    await watched(episode: 7, minutes: 12);
    resolver.hold = Completer<void>();
    await open(tester, catalogue);
    expect(find.textContaining('EP 7'), findsNothing);

    resolver.kept = _link;
    resolver.hold!.complete();
    await settle(tester);
    expect(find.text('Continue · EP 7'), findsOneWidget);
    expect(find.text('12m left'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('a series that ended says so, and starts again', (tester) async {
    source.count = 11;
    await watched(episode: 11, minutes: 24, finale: true);
    await open(tester, plain);
    expect(find.textContaining('EP 11'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.tap(find.text('Watch again'));
    await settle(tester);
    expect(lists.single.playEpisode, 1);
    expect(lists.single.startPositionMs, 0);
    expect(lists.single.resumeFromHistory, isFalse);
  });

  testWidgets('one more came: it plays, and the button offers it', (
    tester,
  ) async {
    source
      ..count = 12
      ..hold = Completer();
    await watched(episode: 11, minutes: 24, finale: true);
    await open(tester, plain);
    await tester.tap(find.text('Watch again'));
    source.hold!.complete();
    await settle(tester);
    expect(lists.single.playEpisode, 12);
    expect(lists.single.resumeFromHistory, isFalse);
    expect(find.text('Continue · EP 12', skipOffstage: false), findsOneWidget);
  });

  testWidgets('a next episode nobody has yet leaves the list open', (
    tester,
  ) async {
    source
      ..count = 5
      ..hold = Completer();
    await watched(episode: 5, minutes: 23);
    await open(tester, plain);
    await tester.tap(find.text('Continue · EP 6'));
    source.hold!.complete();
    await settle(tester);
    expect(lists.single.playEpisode, isNull);
    expect(lists.single.resumeFromHistory, isFalse);
  });

  group('the list, fetched before Play', () {
    testWidgets('is asked for once, and Play uses it', (tester) async {
      source.count = 12;
      await watched(episode: 11, minutes: 24, finale: true);
      await open(tester, plain);
      expect(find.text('Continue · EP 12'), findsOneWidget);
      final before = source.asked.length;
      await tester.tap(find.text('Continue · EP 12'));
      await settle(tester);
      expect(lists.single.playEpisode, 12);
      expect(source.asked, hasLength(before));
    });

    testWidgets('is not asked for by a page left at once', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      await open(tester, plain, settled: false);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
      expect(source.asked.where((a) => a.startsWith('episodes')), isEmpty);
    });

    testWidgets('puts its episodes on the page, opened where Play would', (
      tester,
    ) async {
      source.count = 30;
      await watched(episode: 11, minutes: 24);
      await open(tester, plain);
      expect(find.byType(DetailEpisodeStrip), findsOneWidget);
      expect(find.text('Episode 12'), findsOneWidget);
      expect(find.text('Episode 1'), findsNothing);

      await tester.tap(find.text('Episode 12'));
      await settle(tester);
      expect(lists.single.playEpisode, 12);
    });

    testWidgets('says a title cannot be played before Play is tapped', (
      tester,
    ) async {
      source.notice = SourceNotice.noPlayer;
      await open(tester, plain);
      expect(find.text('Play'), findsNothing);
      expect(find.byType(DetailEpisodeStrip), findsNothing);
    });

    testWidgets('but not one that only opens another way', (tester) async {
      source.notice = SourceNotice.isSeries;
      await open(tester, plain);
      expect(find.text('Play'), findsWidgets);
    });

    testWidgets('leaves no gap when the source has nothing', (tester) async {
      source.episodesError = 'down';
      await open(tester, plain);
      expect(find.byType(DetailEpisodeStrip), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('a list that is late, or never comes,', () {
    const other = CatalogueLink(
      providerId: 'other',
      providerName: 'Other',
      contentUrl: _other,
      catalogueId: 'cat:anilist',
    );
    B bloc<B extends StateStreamableSource<Object?>>(WidgetTester tester) =>
        tester.element(find.byType(CustomScrollView).first).read<B>();
    PlaybackEntity? shown(WidgetTester tester) => tester
        .widget<DetailEpisodeStrip>(find.byType(DetailEpisodeStrip))
        .playback;
    void reload(WidgetTester tester) => bloc<DetailBloc>(
      tester,
    ).add(DetailLoad(_cat, provider: 'cat:anilist', hint: hint, silent: true));

    testWidgets('is not shown under the source that took over', (tester) async {
      final late = source.hold = Completer<void>();
      source.count = 12;
      resolver.kept = _link;
      await open(tester, catalogue);
      expect(source.asked, ['episodes src $_src']);

      resolver.kept = other;
      reload(tester);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(_playsFrom('Other'), findsOneWidget);
      late.complete();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(shown(tester), isNull);
      await settle(tester);
      expect(shown(tester)?.provider, 'other');
    });

    testWidgets('is asked of the new source by a Play that was waiting', (
      tester,
    ) async {
      final late = source.hold = Completer<void>();
      source.count = 12;
      resolver.kept = _link;
      await open(tester, catalogue);
      await tester.tap(find.text('Play').first);
      await tester.pump(const Duration(milliseconds: 50));

      source.hold = null;
      resolver.kept = other;
      reload(tester);
      await settle(tester);
      late.complete();
      await settle(tester);
      expect(lists.single.provider, 'other');
      expect(lists.single.playEpisode, 1);
    });

    testWidgets('does not open over a source picked while it was out', (
      tester,
    ) async {
      final late = source.hold = Completer<void>();
      source.count = 12;
      await open(tester, plain);
      await tester.tap(find.text('Play').first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await settle(tester);
      await tester.tap(find.text('Find other sources'));
      await settle(tester);
      await tester.tap(
        find.byIcon(Icons.play_circle_fill_rounded),
        warnIfMissed: false,
      );
      await settle(tester);
      expect(played, hasLength(1));
      late.complete();
      await settle(tester);
      expect(lists, isEmpty);
    });

    testWidgets('leaves no cards waiting after a refresh either', (
      tester,
    ) async {
      source.episodesError = 'down';
      await open(tester, plain);
      await pull(tester);
      expect(find.byType(DetailEpisodeStrip), findsNothing);
    });

    testWidgets('is asked for once by a page opened to play', (tester) async {
      source.hold = Completer<void>();
      await open(
        tester,
        const DetailArgs(contentUrl: _src, provider: 'src', autoPlay: true),
      );
      source.hold!.complete();
      await settle(tester);
      expect(source.asked.where((a) => a.startsWith('episodes')), hasLength(1));
      expect(lists, hasLength(1));
    });

    testWidgets('still comes after its Play was given up on', (tester) async {
      source
        ..count = 12
        ..hold = Completer<void>();
      await open(tester, plain, settled: false);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Play').first);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      source.hold!.complete();
      await settle(tester);
      expect(lists, isEmpty);
      expect(shown(tester)?.episodes, hasLength(12));
      expect(source.asked.where((a) => a.startsWith('episodes')), hasLength(1));
    });

    testWidgets('is asked for again by Try again, empty or not', (
      tester,
    ) async {
      source.empty = true;
      await open(tester, plain);
      await tester.tap(find.text('Play').first);
      await settle(tester);
      source.empty = false;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(lists.single.playEpisode, 1);
    });

    testWidgets('takes Play out of the bar when it cannot be played', (
      tester,
    ) async {
      source
        ..notice = SourceNotice.noPlayer
        ..hold = Completer<void>()
        ..related = [for (var i = 0; i < 30; i++) _similar];
      await open(tester, plain);
      for (final by in [-700.0, -100.0]) {
        await tester.drag(find.byType(CustomScrollView).first, Offset(0, by));
        await settle(tester);
      }
      expect(find.byTooltip('Play'), findsOneWidget);
      source.hold!.complete();
      await settle(tester);
      expect(find.byTooltip('Play'), findsNothing);
    });

    testWidgets('was the saved one: the next is not offline', (tester) async {
      final saved = MemoryTitles()
        ..saved[_src] = const OfflineTitle(
          contentUrl: _src,
          provider: 'src',
          title: 'Plain title',
          isSerial: true,
          savedAt: 1,
          episodes: [
            EpisodeEntity(episode: 1, label: '1', mediaRef: 'a1'),
            EpisodeEntity(episode: 2, label: '2', mediaRef: 'a2'),
          ],
        );
      getIt
        ..unregister<EpisodesBloc>()
        ..registerFactory(
          () =>
              EpisodesBloc(useCase: GetEpisodesUseCase(source), offline: saved),
        );
      source
        ..count = 12
        ..episodesError = 'down';
      final router = await open(tester, plain);
      await tester.tap(find.text('Play').first);
      await settle(tester);
      expect(lists.single.offline, isTrue);
      router.pop();
      await settle(tester);

      source.episodesError = null;
      await pull(tester);
      expect(shown(tester)?.episodes, hasLength(12));
      await tester.tap(find.text('See all').first);
      await settle(tester);
      expect(lists.last.offline, isFalse);
    });
  });

  group('the part of a long run being watched', () {
    setUp(
      () => source
        ..count = 100
        ..total = 1000,
    );

    Future<void> download(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Download'));
      await settle(tester);
      await tester.tap(find.text('Download'));
      await settle(tester);
    }

    testWidgets('is offered for download once, however often asked', (
      tester,
    ) async {
      await watched(episode: 733, minutes: 24);
      await open(tester, plain);
      source.holdPart = Completer<void>();
      await download(tester);
      await download(tester);
      source.holdPart!.complete();
      await settle(tester);
      expect(find.text('Next episodes'), findsOneWidget);
      expect(find.text('734–738 · 5 episodes'), findsOneWidget);
    });

    testWidgets('and not over the player', (tester) async {
      await watched(episode: 733, minutes: 24);
      final router = await open(tester, plain);
      source.holdPart = Completer<void>();
      await download(tester);
      unawaited(
        router.push(
          '/player',
          extra: const PlayerArgs(title: '', provider: 'src', headers: {}),
        ),
      );
      await settle(tester);
      source.holdPart!.complete();
      await settle(tester);
      expect(find.text('Next episodes'), findsNothing);
    });

    testWidgets('a party does not start at the first episode instead', (
      tester,
    ) async {
      source.partFails = true;
      await watched(episode: 733, minutes: 24);
      await open(tester, plain);
      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await settle(tester);
      await tester.tap(find.text('Watch Party'));
      await settle(tester);
      expect(opened, isEmpty);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('the stream, looked up before Continue', () {
    testWidgets('of an episode already begun', (tester) async {
      source.count = 12;
      prepares = true;
      await watched(episode: 7, minutes: 12);
      await open(tester, plain);
      expect(source.asked.last, 'resolve src a7');
    });

    testWidgets('not of a title nobody has started', (tester) async {
      source.count = 12;
      prepares = true;
      await open(tester, plain);
      expect(source.asked.where((a) => a.startsWith('resolve')), isEmpty);
    });

    testWidgets('nor when it is turned off', (tester) async {
      source.count = 12;
      await watched(episode: 7, minutes: 12);
      await open(tester, plain);
      expect(source.asked.where((a) => a.startsWith('resolve')), isEmpty);
    });
  });

  group('what comes after a finished title', () {
    // With something for the first tab, Relations is not the one that is open.
    setUp(() => source.related = const [_similar]);

    const sequel = AnilistRelation(
      id: 1,
      relationType: 'SEQUEL',
      title: 'Frieren Season 2',
      type: 'ANIME',
      format: 'TV',
      year: 2026,
    );

    testWidgets('is offered once all of it is watched', (tester) async {
      source.count = 12;
      relations.found = const [sequel];
      await watched(episode: 12, minutes: 24);
      await open(tester, plain);
      expect(find.text('Next in the series'), findsOneWidget);
      await tester.ensureVisible(find.text('Frieren Season 2'));
      await settle(tester);
      await tester.tap(find.text('Frieren Season 2'));
      await settle(tester);
      expect(opened.single, 'Frieren Season 2');
    });

    testWidgets('and not asked about before that', (tester) async {
      source.count = 12;
      relations.found = const [sequel];
      await watched(episode: 7, minutes: 24);
      await open(tester, plain);
      expect(find.text('Next in the series'), findsNothing);
      expect(relations.asked, isEmpty);
    });
  });

  group('Download of a series', () {
    Future<void> ask(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Download'));
      await settle(tester);
      await tester.tap(find.text('Download'));
      await settle(tester);
    }

    testWidgets('offers the next few', (tester) async {
      source.count = 30;
      await watched(episode: 11, minutes: 24);
      await open(tester, plain);
      await ask(tester);
      expect(find.text('12–16 · 5 episodes'), findsOneWidget);
      await tester.tap(find.text('Next episodes'));
      await settle(tester);
      expect(batches.added, [
        [12, 13, 14, 15, 16],
      ]);
    });

    testWidgets('asks before a great many', (tester) async {
      source.count = 30;
      await open(tester, plain);
      await ask(tester);
      await tester.tap(find.text('Everything not watched yet'));
      await settle(tester);
      expect(batches.added, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Download'));
      await settle(tester);
      expect(batches.added.single, hasLength(30));
    });

    testWidgets('or opens the list to choose from', (tester) async {
      source.count = 30;
      await open(tester, plain);
      await ask(tester);
      await tester.tap(find.text('Choose episodes'));
      await settle(tester);
      expect(batches.added, isEmpty);
      expect(lists.single.playEpisode, isNull);
    });
  });

  group('Watch party in the menu', () {
    Future<void> menu(WidgetTester tester) async {
      await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
      await settle(tester);
    }

    testWidgets('is there for a source everybody has', (tester) async {
      await open(tester, plain);
      await menu(tester);
      expect(find.text('Watch Party'), findsOneWidget);
    });

    for (final id in ['cs:x', 'jf:home', 'mn:reader']) {
      testWidgets('and not for $id', (tester) async {
        await open(tester, DetailArgs(contentUrl: _src, provider: id));
        await menu(tester);
        expect(find.text('Watch Party'), findsNothing);
      });
    }
  });

  testWidgets('a genre is in the language of the app', (tester) async {
    await open(tester, plain, language: 'ru');
    expect(find.text('Фантастика & Фэнтези'), findsOneWidget);
    await tester.ensureVisible(find.text('Фантастика & Фэнтези'));
    await tester.tap(find.text('Фантастика & Фэнтези'));
    await settle(tester);
    expect((opened.single! as ViewAllEntity).slug, 'sci-fi-fantasy');
  });

  testWidgets('a genre opens on the source the title is from', (tester) async {
    await open(tester, plain);
    await tester.ensureVisible(find.text('Sci-Fi & Fantasy'));
    await tester.tap(find.text('Sci-Fi & Fantasy'));
    await settle(tester);
    final page = opened.single! as ViewAllEntity;
    expect(
      (page.type, page.slug, page.provider),
      ('genre', 'sci-fi-fantasy', 'src'),
    );
  });

  testWidgets('Download of a film shows it is busy, once, and can be let go', (
    tester,
  ) async {
    source
      ..film = true
      ..resolving = Completer<void>();
    await open(tester, plain);
    await tester.ensureVisible(find.text('Download'));
    await tester.tap(find.text('Download'));
    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Download'));
    await settle(tester);
    expect(source.asked.where((a) => a.startsWith('resolve')), hasLength(1));

    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    source.resolving!.complete();
    await settle(tester);
    expect(find.byType(SnackBar), findsNothing);

    await tester.tap(find.text('Download'));
    await settle(tester);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('the ticks in Save show what is saved', (tester) async {
    await open(tester, plain);
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await settle(tester);
    Finder ticked() => find.descendant(
      of: find.widgetWithText(ListTile, 'My List'),
      matching: find.byIcon(Icons.check_circle_rounded),
    );
    CheckedState spoken() => tester
        .getSemantics(find.widgetWithText(ListTile, 'My List'))
        .getSemanticsData()
        .flagsCollection
        .isChecked;
    expect(ticked(), findsNothing);
    expect(spoken(), CheckedState.isFalse);
    await tester.tap(find.widgetWithText(ListTile, 'My List'));
    await settle(tester);
    expect(ticked(), findsOneWidget);
    expect(spoken(), CheckedState.isTrue);
    expect(local.isFavoriteByUrl(_src), isTrue);
    await tester.tap(find.widgetWithText(ListTile, 'My List'));
    await settle(tester);
    expect(ticked(), findsNothing);
    expect(local.getAll(), isEmpty);
    expect(find.text('Removed from My List'), findsOneWidget);
  });

  testWidgets('More puts the title in a folder, and in My List', (
    tester,
  ) async {
    await getIt<ListFolderStore>().create('Winter');
    await open(tester, plain);
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await settle(tester);
    await tester.tap(find.text('Add to folder'));
    await settle(tester);
    await tester.tap(find.text('Winter'));
    await settle(tester);
    expect(getIt<ListFolderStore>().folders().single.holds({_src}), isTrue);
    expect(local.isFavoriteByUrl(_src), isTrue);
  });

  DetailArgs card({String title = 'Plain title'}) => DetailArgs(
    contentUrl: _src,
    provider: 'src',
    preview: MovieEntity.brief(title: title, url: _src, provider: 'src'),
  );

  testWidgets('what was tapped stays put from the first frame to the page', (
    tester,
  ) async {
    source.loading = Completer<void>();
    await open(tester, card());
    final header = find.byType(DetailHeroBackground);
    final title = find.descendant(
      of: header,
      matching: find.text('Plain title'),
    );
    final back = find.byType(DetailCircleButton).first;
    expect(title, findsOneWidget);
    expect(
      find.ancestor(of: header, matching: find.byType(Shimmer)),
      findsNothing,
    );
    expect(find.byType(Shimmer), findsOneWidget);
    final before = [
      tester.getRect(header),
      tester.getRect(title),
      tester.getRect(back),
      tester.getRect(find.byKey(const ValueKey('play-placeholder'))),
    ];

    source.loading!.complete();
    await settle(tester);
    expect(find.byType(Shimmer), findsNothing);
    final after = [
      tester.getRect(header),
      tester.getRect(title),
      tester.getRect(back),
      tester.getRect(find.widgetWithText(ElevatedButton, 'Play').first),
    ];
    for (final (i, rect) in before.indexed) {
      expect(after[i], rectMoreOrLessEquals(rect, epsilon: 0.01), reason: '$i');
    }
  });

  testWidgets('with nothing known, Play still loads where it will be', (
    tester,
  ) async {
    source.loading = Completer<void>();
    await open(tester, plain);
    final before = tester.getRect(
      find.byKey(const ValueKey('play-placeholder')),
    );
    source.loading!.complete();
    await settle(tester);
    final play = tester.getRect(find.widgetWithText(ElevatedButton, 'Play'));
    final header = tester.getRect(find.byType(DetailHeroBackground));
    // Under the header, whose height depends on a poster not known yet.
    expect(before.top - 440, moreOrLessEquals(play.top - header.bottom));
    expect(before.size, play.size);
  });

  testWidgets('on a tablet Play and its placeholder are as wide', (
    tester,
  ) async {
    source.loading = Completer<void>();
    await open(tester, card(), size: const Size(1194, 834));
    final before = tester.getRect(
      find.byKey(const ValueKey('play-placeholder')),
    );
    source.loading!.complete();
    await settle(tester);
    final play = tester.getRect(find.widgetWithText(ElevatedButton, 'Play'));
    expect(play.width, 460);
    expect(before, rectMoreOrLessEquals(play, epsilon: 0.01));
  });

  testWidgets('a slow source is named, with a way out', (tester) async {
    SourceNames.shared.take([_Manager().getProvider('src')!]);
    source.loading = Completer<void>();
    await open(tester, card());
    final play = find.byKey(const ValueKey('play-placeholder'));
    final before = tester.getRect(play);
    expect(find.text('Find other sources'), findsNothing);

    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Other has not answered yet'), findsOneWidget);
    expect(tester.getRect(play), rectMoreOrLessEquals(before, epsilon: 0.01));

    await tester.tap(find.text('Find other sources'));
    await settle(tester);
    await tester.tap(
      find.byIcon(Icons.play_circle_fill_rounded),
      warnIfMissed: false,
    );
    await settle(tester);
    expect(played.single.provider, 'other');

    source.loading!.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a name there is nothing to look for elsewhere', (
    tester,
  ) async {
    source.loading = Completer<void>();
    await open(tester, card(title: ''));
    await tester.pump(const Duration(seconds: 9));
    expect(find.text('Find other sources'), findsNothing);
    source.loading!.complete();
    await settle(tester);
  });

  List<String> tabs(WidgetTester tester) => [
    for (final tab in tester.widgetList<Tab>(find.byType(Tab))) tab.text!,
  ];

  testWidgets('the page opens on a tab with something in it', (tester) async {
    source.cast = const [CastEntity(id: '1', name: 'Someone', image: '')];
    await open(tester, plain);
    expect(tabs(tester), ['Cast', 'Relations', 'Comments']);
    expect(find.text('Someone', skipOffstage: false), findsOneWidget);

    // A refresh can bring what was not there.
    source.related = const [_similar];
    await pull(tester);
    expect(tabs(tester), ['Similar', 'Relations', 'Cast', 'Comments']);
    expect(find.text('Someone', skipOffstage: false), findsOneWidget);
  });

  for (final (language, towards) in const [('en', -1.0), ('ar', 1.0)]) {
    testWidgets('a swipe brings in the tab beside it, in $language', (
      tester,
    ) async {
      source
        ..related = const [_similar]
        ..cast = const [CastEntity(id: '1', name: 'Someone', image: '')];
      await open(
        tester,
        plain,
        language: language,
        size: const Size(390, 1600),
      );
      expect(find.text('Alike'), findsOneWidget);
      final next = tester.getCenter(find.text('Relations')).dx;
      final open_ = tester.getCenter(find.text('Similar')).dx;
      expect((next - open_).sign, -towards);

      final pane = find.text('Alike');
      TabController strip() =>
          tester.widget<TabBar>(find.byType(TabBar)).controller!;
      await tester.dragFrom(tester.getCenter(pane), Offset(-towards * 90, 0));
      await settle(tester);
      expect(strip().index, 0);
      await tester.dragFrom(tester.getCenter(pane), Offset(towards * 90, 0));
      await settle(tester);
      expect(strip().index, 1);
    });
  }

  testWidgets('a film with nothing to play is looked for with its year', (
    tester,
  ) async {
    source
      ..film = true
      ..empty = true;
    await open(tester, plain);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Play'));
    await settle(tester);
    expect(elsewhere.year, 2024);
  });

  testWidgets('the episode list knows the year of its series', (tester) async {
    await open(tester, plain);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Play'));
    await settle(tester);
    expect(lists.single.year, 2024);
  });

  testWidgets('a film says when it would end', (tester) async {
    source
      ..film = true
      ..duration = '2h 28m';
    await open(tester, plain);
    expect(find.textContaining('Ends at '), findsOneWidget);
  });

  testWidgets('a started film ends when what is left of it does', (
    tester,
  ) async {
    source
      ..film = true
      ..duration = '2h 28m';
    await watched(minutes: 10);
    final before = DateTime.now();
    await open(tester, plain);
    const left = Duration(minutes: 14);
    String at(DateTime now) =>
        'Ends at ${DateFormat.jm('en').format(now.add(left))}';
    final shown = tester.widget<Text>(find.textContaining('Ends at ')).data;
    expect(
      [at(before), at(DateTime.now())].map(_plainSpaces),
      contains(_plainSpaces(shown!)),
    );
  });

  group('the synopsis in the language of the app', () {
    const own = 'The hero and his friends go back for the others.';
    setUp(() {
      source
        ..description = own
        ..tmdbId = 5;
      synopsis.texts['ru 5'] = 'История о герое.';
    });

    testWidgets('takes the place of an English one', (tester) async {
      await open(tester, plain, language: 'ru');
      expect(find.text('История о герое.'), findsOneWidget);
      expect(find.text(own), findsNothing);
    });

    for (final title in ['Hero Season 3', 'Hero 2nd Season', 'Hero 3 сезон']) {
      testWidgets('is the whole show\'s, and not that of $title', (
        tester,
      ) async {
        source.title = title;
        await open(tester, plain, language: 'ru');
        expect(find.text(own), findsOneWidget);
        expect(find.text('История о герое.'), findsNothing);
      });
    }

    testWidgets('does not replace one that came in it meanwhile', (
      tester,
    ) async {
      synopsis.hold = Completer<void>();
      await open(tester, plain, language: 'ru');
      source.description = 'Герой возвращается за друзьями.';
      await pull(tester);
      synopsis.hold!.complete();
      await settle(tester);
      expect(find.text('Герой возвращается за друзьями.'), findsOneWidget);
      expect(find.text('История о герое.'), findsNothing);
    });
  });

  testWidgets('a key opens the synopsis, and shows where it is', (
    tester,
  ) async {
    source.description = 'Long enough to need more than three lines. ' * 12;
    await open(tester, plain);
    Focus.of(tester.element(find.text('Show more'))).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.text('Show less'), findsOneWidget);

    final play = tester
        .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Play'))
        .style!
        .side!;
    expect(play.resolve({WidgetState.focused})!.width, greaterThan(1));
    expect(play.resolve({}), isNull);
  });

  testWidgets('a length nobody can read is left at that', (tester) async {
    source
      ..film = true
      ..duration = 'long';
    await open(tester, plain);
    expect(find.text('long'), findsOneWidget);
    expect(find.textContaining('Ends at '), findsNothing);
  });

  testWidgets('a series says nothing about an end', (tester) async {
    source.duration = '24 min';
    await open(tester, plain);
    expect(find.text('24m'), findsOneWidget);
    expect(find.textContaining('Ends at '), findsNothing);
  });

  testWidgets('a problem with playing goes to support, with the title', (
    tester,
  ) async {
    await open(tester, plain);
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await settle(tester);
    await tester.tap(find.text('Report a problem'));
    await settle(tester);
    expect(find.text('Inappropriate content or copyright'), findsOneWidget);
    await tester.tap(find.text('It does not play, or something is wrong'));
    await settle(tester);
    final request = opened.single! as SupportRequestArgs;
    expect(request.category, SupportCategory.playback);
    expect(request.provider, 'src');
    expect(request.content, 'Plain title\n$_src');
  });

  group('a title that is not out', () {
    testWidgets('says the day it comes out', (tester) async {
      api
        ..status = 'NOT_YET_RELEASED'
        ..airing = AnilistAiring(
          episode: 1,
          airingAt: DateTime(2030, 4, 9, 20).millisecondsSinceEpoch ~/ 1000,
        );
      await open(tester, catalogue);
      expect(
        find.text(
          'This title comes out on Apr 9, 2030. Until then no source has it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Find a source'), findsOneWidget);
    });

    testWidgets('says so when the day is not known', (tester) async {
      api.status = 'NOT_YET_RELEASED';
      await open(tester, catalogue);
      expect(
        find.text('This title is not out yet, so no source has it.'),
        findsOneWidget,
      );
    });

    testWidgets('and one that is out is still the sources\' to carry', (
      tester,
    ) async {
      api
        ..status = 'RELEASING'
        ..airing = AnilistAiring(
          episode: 1,
          airingAt: DateTime(2030, 4, 9).millisecondsSinceEpoch ~/ 1000,
        );
      await open(tester, catalogue);
      expect(
        find.textContaining('None of your sources has this title.'),
        findsOneWidget,
      );
    });

    testWidgets('sources that did not answer come first', (tester) async {
      api.status = 'NOT_YET_RELEASED';
      resolver.miss = CatalogueMiss.sourcesUnreachable;
      await open(tester, catalogue);
      expect(
        find.textContaining('Your sources did not answer in time.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('a scroll moves the page without painting it again', (
    tester,
  ) async {
    source
      ..description = 'Long enough to need more than three lines. ' * 12
      ..count = 12
      ..related = [_similar];
    await open(tester, plain);
    expect(
      find.descendant(
        of: find.byType(DetailContentHeader),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );

    final scroll = tester
        .widget<CustomScrollView>(find.byType(CustomScrollView).first)
        .controller!;
    final still = [
      find.text('Play'),
      find.text('Episodes'),
      find.textContaining('Long enough'),
      find.text('Alike', skipOffstage: false),
    ].map((f) => tester.renderObject(f.first)).toSet();
    // The first frame docks nothing and folds nothing, but layers settle.
    scroll.jumpTo(4);
    await tester.pump(const Duration(milliseconds: 16));

    const frames = 20;
    final painted = <RenderObject>{};
    var rebuilt = 0;
    debugOnProfilePaint = painted.add;
    debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
    for (var i = 0; i < frames; i++) {
      scroll.jumpTo(scroll.offset + 10);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnProfilePaint = null;
    debugOnRebuildDirtyWidget = null;
    expect(painted.intersection(still), isEmpty);
    expect(rebuilt / frames, lessThan(25));
  });

  testWidgets('a swipe between tabs ticks, a tap leaves it to the strip', (
    tester,
  ) async {
    source.related = [_similar];
    var ticks = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks++;
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await open(tester, plain);
    await tester.tap(find.text('Relations'));
    await settle(tester);
    expect(ticks, 0);

    await tester.flingFrom(
      tester.getTopLeft(find.byType(DetailTabPanes)) + const Offset(100, 20),
      const Offset(200, 0),
      900,
    );
    await settle(tester);
    expect(ticks, 1);
  });

  testWidgets('the name is read once, and back comes before it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, plain);
    final read = tester.semantics.simulatedAccessibilityTraversal().toList();
    final names = read.where((n) => n.label == 'Plain title').toList();
    expect(names, hasLength(1));
    expect(names.single.getSemanticsData().flagsCollection.isHeader, isTrue);
    expect(
      read.indexWhere((n) => n.label == 'Back'),
      lessThan(read.indexOf(names.single)),
    );
    handle.dispose();
  });

  testWidgets('a page that did not load has one main action', (tester) async {
    source.error = 'SocketException: failed';
    await open(tester, plain);
    final retry = tester
        .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'Retry'))
        .style!;
    expect(retry.backgroundColor!.resolve({}), Colors.white);
    expect(retry.foregroundColor!.resolve({}), Colors.black);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('large text keeps the episode on the main button', (
    tester,
  ) async {
    await HistoryService().save(
      const HistoryItem(
        contentUrl: _src,
        provider: 'src',
        title: 'Plain title',
        isSerial: true,
        episodeNumber: 15,
        episodeIndex: 14,
        place: 'S2 E3',
        positionMs: 600000,
        durationMs: 1440000,
        watchedAt: 1,
      ),
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    source.count = 24;
    await open(tester, plain, language: 'ru');
    final label = find.descendant(
      of: find.byType(ElevatedButton),
      matching: find.textContaining('Продолжить'),
    );
    expect(
      tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.getRect(label).right,
      lessThanOrEqualTo(tester.getRect(find.byType(ElevatedButton)).right),
    );
  });

  testWidgets('genres run to the edge of the screen', (tester) async {
    await open(tester, plain);
    final row = find.ancestor(
      of: find.text('Sci-Fi & Fantasy'),
      matching: find.byType(SingleChildScrollView),
    );
    expect(tester.getRect(row).left, 0);
    expect(tester.getRect(find.text('Sci-Fi & Fantasy')).left, 16 + 14);
  });

  testWidgets('the menu has one line under the title', (tester) async {
    await open(tester, plain);
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await settle(tester);
    final first = tester.getRect(find.text('Find other sources')).top;
    final lines = find
        .byType(Divider)
        .evaluate()
        .where(
          (e) =>
              tester.getRect(find.byElementPredicate((x) => x == e)).top <
              first,
        );
    expect(lines, hasLength(1));
  });
}
