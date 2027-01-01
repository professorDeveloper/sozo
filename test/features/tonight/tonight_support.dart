import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/entities/related_entity.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';
import 'package:soplay/features/download/domain/entities/offline_title.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/domain/entities/home_section_entity.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/home/domain/entities/view_all_paging_entity.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/domain/usecase/home_usecase.dart';
import 'package:soplay/features/home/domain/usecase/view_all_usecase.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_event.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/data/tonight_store.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

class FakeHive implements HiveService {
  String provider = 'src';
  String mode = 'video';
  bool incognito = false;
  bool adult = false;

  @override
  final ValueNotifier<bool> adultContentChanged = ValueNotifier(false);
  @override
  final ValueNotifier<bool> contentModeChanged = ValueNotifier(false);
  @override
  String getCurrentProvider() => provider;
  @override
  String getContentMode() => mode;
  @override
  bool get isIncognito => incognito;
  @override
  bool get showAdultContent => adult;
  @override
  UserModel? getUser() => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeLists implements UserListsRepository {
  final kinds = <UserListKind, List<FavoriteEntity>>{};

  @override
  final ValueNotifier<int> changes = ValueNotifier(0);
  @override
  List<FavoriteEntity> cached(UserListKind kind) => kinds[kind] ?? const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeDownloads implements DownloadRepository {
  final rows = <DownloadItem>[];

  @override
  final ValueNotifier<int> revision = ValueNotifier(0);
  @override
  List<DownloadItem> items() => rows;
  @override
  String? thumbnailPathOf(DownloadItem item) => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeOffline implements OfflineTitleRepository {
  final titles = <String, OfflineTitle>{};

  @override
  OfflineTitle? get(String contentUrl) => titles[contentUrl];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeProviders implements ProviderManager {
  @override
  List<ProviderEntity> providers = [source('src'), source('other')];

  @override
  ProviderEntity? getProvider(String id) =>
      providers.where((p) => p.id == id).firstOrNull;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeCatalogues implements CatalogueResolver {
  final links = <String, CatalogueLink>{};

  @override
  CatalogueLink? remembered(String catalogueId, String contentUrl) =>
      links[contentUrl];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeHealth implements SourceHealthStore {
  final down = <String>{};

  @override
  bool isDown(String id, {String? key}) => down.contains(id);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeHome implements HomeRepository {
  /// Rows by genre slug. A slug that is not here does not answer.
  final genrePages = <String, List<MovieEntity>>{};
  final asked = <String>[];
  Completer<void>? gate;
  HomeDataEntity? home;
  List<GenreEntity> genres = const [];

  @override
  Future<Result<HomeDataEntity>> loadHome() async => switch (home) {
    final home? => Success(home),
    null => Failure(Exception('no home')),
  };

  @override
  Future<Result<List<GenreEntity>>> loadGenres() async => Success(genres);

  @override
  Future<Result<ViewAllPagingEntity>> loadViewAll({
    required String key,
    required String slug,
    int page = 1,
    String? provider,
  }) async {
    asked.add('$key/$slug/$page');
    await gate?.future;
    final items = genrePages[slug];
    if (items == null) return Failure(Exception('no answer'));
    return Success(
      ViewAllPagingEntity(
        page: page,
        totalPages: 1,
        provider: provider ?? '',
        items: page == 1 ? items : const [],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeDetail implements DetailRepository {
  final pages = <String, DetailEntity>{};
  final asked = <String>[];

  @override
  Future<Result<DetailEntity>> getDetail(
    String contentUrl, {
    String? provider,
    bool fresh = false,
  }) async {
    asked.add(contentUrl);
    return switch (pages[contentUrl]) {
      final page? => Success(page),
      null => Failure(Exception('no page')),
    };
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _LocalList implements MyListRepository {
  _LocalList(this.local);
  final MyListLocalDataSource local;

  @override
  Future<Result<void>> addFavorite(FavoriteEntity entity) async {
    await local.add(entity);
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> removeFavorite(String contentUrl) async {
    await local.removeByUrl(contentUrl);
    return const Success<void>(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The real lists, history and store over boxes in memory, with a source that
/// answers what a test tells it to.
class TonightWorld {
  DateTime now = DateTime(2026, 12, 30, 21);
  bool offline = false;

  final hive = FakeHive();
  final lists = FakeLists();
  final downloads = FakeDownloads();
  final offlineTitles = FakeOffline();
  final providers = FakeProviders();
  final catalogues = FakeCatalogues();
  final health = FakeHealth();
  final home = FakeHome();
  final detail = FakeDetail();
  late final MyListLocalDataSource myList;
  late final PrivateListService private;
  late final HistoryService history;
  late final TonightStore store;
  late final TonightPool pool;

  static Future<TonightWorld> open() async {
    await getIt.reset();
    ProfileScope.reset();
    for (final box in const [
      AppConstants.settingsBox,
      AppConstants.historyBox,
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    final world = TonightWorld();
    SourceNames.shared = SourceNames()..take(world.providers.providers);
    getIt.registerSingleton<HiveService>(world.hive);
    world
      ..myList = MyListLocalDataSource()
      ..private = PrivateListService()
      ..history = HistoryService()
      ..store = TonightStore(now: () => world.now);
    world.pool = TonightPool(
      hive: world.hive,
      history: world.history,
      myList: world.myList,
      privateList: world.private,
      lists: world.lists,
      downloads: GetDownloadsUseCase(world.downloads),
      offlineTitles: world.offlineTitles,
      providers: world.providers,
      catalogues: world.catalogues,
      health: world.health,
      viewAll: ViewAllUseCase(world.home),
      detail: GetDetailUseCase(world.detail),
      store: world.store,
      hasNoNetwork: () async => world.offline,
      now: () => world.now,
    );
    final repository = _LocalList(world.myList);
    getIt
      ..registerSingleton<TonightPool>(world.pool)
      ..registerSingleton<HistoryService>(world.history)
      ..registerSingleton<MyListLocalDataSource>(world.myList)
      ..registerSingleton<PrivateListService>(world.private)
      ..registerSingleton<UserListsRepository>(world.lists)
      ..registerSingleton<CatalogueResolver>(world.catalogues)
      ..registerSingleton<AddFavoriteUseCase>(AddFavoriteUseCase(repository))
      ..registerSingleton<RemoveFavoriteUseCase>(
        RemoveFavoriteUseCase(repository),
      );
    return world;
  }

  static Future<void> close() async {
    ProfileScope.reset();
    await getIt.reset();
    await Hive.close();
  }

  /// Home as the app has it once [home] has been given its rows.
  Future<HomeBloc> homeBloc() async {
    final bloc = HomeBloc(
      useCase: HomeUseCase(home),
      currentProvider: hive.getCurrentProvider,
    );
    if (home.home != null) {
      bloc.add(HomeLoad());
      await pumpEventQueueOf(bloc);
    }
    return bloc;
  }

  Future<void> save(String title, {String provider = 'src', int daysAgo = 3}) =>
      myList.add(
        favorite(title, provider: provider),
        addedAt: now.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch,
      );

  Future<void> watch(
    String title, {
    String provider = 'src',
    double progress = 0.5,
    int? episode,
    bool finale = false,
    int daysAgo = 10,
    String? url,
  }) => history.save(
    HistoryItem(
      contentUrl: url ?? urlOf(title, provider),
      provider: provider,
      title: title,
      isSerial: episode != null,
      episodeIndex: episode == null ? null : episode - 1,
      episodeNumber: episode,
      positionMs: (progress * 6000000).round(),
      durationMs: 6000000,
      watchedAt: now.subtract(Duration(days: daysAgo)).millisecondsSinceEpoch,
      isFinale: finale,
    ),
  );

  void download(String title, {String provider = 'src', int? episode}) {
    downloads.rows.add(
      DownloadItem(
        id: title,
        contentUrl: urlOf(title, provider),
        provider: provider,
        title: title,
        sourceUrl: '',
        relativePath: '',
        createdAt: 1,
        status: DownloadStatus.completed,
        isSerial: episode != null,
        episodeNumber: episode,
      ),
    );
    downloads.revision.value++;
  }
}

Future<void> pumpEventQueueOf(HomeBloc bloc) async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.value();
  }
}

String urlOf(String title, [String provider = 'src']) =>
    'https://$provider/$title';

ProviderEntity source(String id, {bool nsfw = false}) => ProviderEntity(
  id: id,
  name: id.toUpperCase(),
  image: '',
  url: '',
  description: '',
  domains: const [],
  nsfw: nsfw,
);

FavoriteEntity favorite(String title, {String provider = 'src'}) =>
    FavoriteEntity(
      provider: provider,
      contentUrl: urlOf(title, provider),
      title: title,
      thumbnail: '',
    );

MovieEntity movie(
  String title, {
  String provider = 'src',
  double? rating,
  int? year,
  String category = '',
}) => MovieEntity(
  externalId: '',
  title: title,
  description: '',
  slug: '',
  url: urlOf(title, provider),
  provider: provider,
  thumbnail: null,
  year: year,
  rating: rating,
  qualities: null,
  category: category,
);

GenreEntity genre(String slug, [String name = '']) =>
    GenreEntity(provider: 'src', slug: slug, image: '', url: '', name: name);

HomeDataEntity homeOf(
  Map<String, List<MovieEntity>> rails, {
  String provider = 'src',
}) => HomeDataEntity(
  provider: provider,
  banner: const [],
  categories: const [],
  genres: const [],
  sections: [
    for (final MapEntry(key: label, value: items) in rails.entries)
      HomeSectionEntity(
        key: label,
        label: label,
        viewAll: ViewAllEntity(slug: label, type: 'section'),
        items: items,
      ),
  ],
);

DetailEntity page(
  String title, {
  int? year,
  double? score,
  List<String> genres = const [],
  bool isSerial = false,
  List<String> related = const [],
}) => DetailEntity(
  provider: 'src',
  contentId: '',
  contentUrl: urlOf(title),
  title: title,
  description: '',
  thumbnail: null,
  year: year,
  duration: null,
  country: null,
  director: null,
  genres: genres,
  cast: const [],
  likes: 0,
  dislikes: 0,
  isSerial: isSerial,
  isFavorited: null,
  screenshots: const [],
  score: score,
  related: [
    for (final other in related)
      RelatedEntity(
        provider: '',
        externalId: '',
        title: other,
        description: '',
        slug: '',
        contentUrl: urlOf(other),
        thumbnail: null,
        year: null,
        rating: 0,
        qualities: const [],
        category: '',
      ),
  ],
);
