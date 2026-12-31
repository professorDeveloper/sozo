import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/download/domain/entities/downloaded_title.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/usecase/view_all_usecase.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/tonight/data/tonight_store.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';
import 'package:soplay/features/tonight/domain/tonight_picker.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

/// Everything that could be watched tonight, read from where the rest of the
/// app already keeps it.
class TonightPool {
  TonightPool({
    required this.hive,
    required this.history,
    required this.myList,
    required this.privateList,
    required this.lists,
    required this.downloads,
    required this.offlineTitles,
    required this.providers,
    required this.catalogues,
    required this.health,
    required this.viewAll,
    required this.detail,
    required this.store,
    required this.hasNoNetwork,
    this.edition = Edition.app,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final HiveService hive;
  final HistoryService history;
  final MyListLocalDataSource myList;
  final PrivateListService privateList;
  final UserListsRepository lists;
  final GetDownloadsUseCase downloads;
  final OfflineTitleRepository offlineTitles;
  final ProviderManager providers;
  final CatalogueResolver catalogues;
  final SourceHealthStore health;
  final ViewAllUseCase viewAll;
  final GetDetailUseCase detail;
  final TonightStore store;
  final Future<bool> Function() hasNoNetwork;
  final Edition edition;
  final DateTime Function() now;

  static const Duration _longSaved = Duration(days: 30);
  static const int _likeFrom = 2;
  static const int _likeAmong = 6;
  static const int _mostLearnt = 200;

  final Map<String, DetailEntity> _learnt = {};

  late final Listenable changes = Listenable.merge([
    history.revision,
    myList.revision,
    privateList.revision,
    lists.changes,
    downloads.revision,
    hive.adultContentChanged,
    hive.contentModeChanged,
  ]);

  /// The readers have no evening film to offer.
  bool get isWatching =>
      ContentMode.fromId(hive.getContentMode()) == ContentMode.video;

  String get source => hive.getCurrentProvider();

  String get askedName {
    final name = sourceName(source);
    return name.isEmpty ? 'profile.provider'.tr() : name;
  }

  TonightPicker picker({
    TonightMood? mood,
    TonightKind? kind,
    bool offline = false,
    bool unsureOfMood = false,
  }) {
    final rows = _latestRows();
    final watched = lists.cached(UserListKind.watched);
    final dropped = lists.cached(UserListKind.dropped);
    final private = privateList.getAll();
    final chosen = {
      for (final kind in const [UserListKind.watching, UserListKind.watchLater])
        for (final title in lists.cached(kind)) title.contentUrl,
    };
    final finished = [
      for (final row in rows)
        if (_isFinished(row) && !chosen.contains(row.contentUrl)) row,
    ];
    return TonightPicker(
      now: now(),
      seed: tonightSeed(now()),
      mood: mood,
      kind: kind,
      passed: store.passed,
      watched: TonightTitles(
        urls: [
          for (final title in watched) title.contentUrl,
          for (final row in finished) row.contentUrl,
        ],
        titles: [
          for (final title in watched) title.title,
          for (final row in finished) row.title,
        ],
      ),
      dropped: TonightTitles(
        urls: [for (final title in dropped) title.contentUrl],
        titles: [for (final title in dropped) title.title],
      ),
      private: TonightTitles(
        urls: [for (final title in private) title.contentUrl],
        titles: [for (final title in private) title.title],
        at: private.isEmpty ? null : privateList.contains,
      ),
      hideAdult: !hive.showAdultContent,
      kids: ProfileScope.isKids,
      offline: offline,
      unsureOfMood: unsureOfMood,
      plays: _plays,
    );
  }

  /// A title said no to and made private since is not kept here by name.
  Future<void> forgetPrivate() {
    final private = picker().private;
    return store.forget(
      (key, _) => private.names.contains(key) || private.urls.contains(key),
    );
  }

  /// What the person already chose, all of it on the device.
  List<TonightCandidate> own() => [
    for (final entry in continueWatching(_videoRows()))
      if (!_barelyOpened(entry))
        _candidate(
          MovieEntity.brief(
            title: entry.item.title,
            url: entry.item.contentUrl,
            provider: entry.item.provider,
            thumbnail: entry.item.thumbnail,
          ),
          StoppedReason(entry),
          kind: entry.item.isSerial && !isOneFilm(entry.item)
              ? TonightKind.series
              : TonightKind.film,
        ),
    for (final saved in edition.only(myList.getAll(), (m) => m.provider))
      if (_isVideo(saved.provider))
        _candidate(_brief(saved), SavedReason(since: _since(saved.addedAt))),
    for (final later in edition.only(
      lists.cached(UserListKind.watchLater),
      (m) => m.provider,
    ))
      if (_isVideo(later.provider))
        _candidate(_brief(later), const WatchLaterReason()),
    for (final title in DownloadedTitle.group(
      downloads(),
      snapshotOf: offlineTitles.get,
    ))
      if (!title.isReader && title.lead.contentUrl.isNotEmpty)
        _downloaded(title),
  ];

  /// The rows Home is showing.
  List<TonightCandidate> rails(HomeDataEntity home) => [
    for (final section in home.sections)
      if (!_isListOfTheirs(section.key, section.label))
        for (final movie in section.items)
          if (_isVideo(movie.provider.isEmpty ? home.provider : movie.provider))
            _candidate(
              _from(movie, provider: home.provider),
              RailReason(section.label),
              kind: TonightKind.of(
                '${section.key} ${section.viewAll.slug} ${section.label}',
              ),
              genres: _genreOfRail(section.viewAll.type, section.label),
            ),
  ];

  /// A page of [genre] at the source in use, or null when it did not answer.
  Future<List<TonightCandidate>?> genrePage(
    GenreEntity genre, {
    int page = 1,
  }) async {
    final source = this.source;
    if (!_plays(source)) return null;
    final answer = await _quietly(
      () => viewAll('genre', genre.slug, page, provider: source),
    );
    final found = answer?.getOrNull();
    if (found == null) return null;
    return [
      for (final movie in found.items)
        _candidate(
          _from(movie, provider: source),
          GenreReason(genre.label),
          genres: {genre.label, genre.slug},
        ),
    ];
  }

  /// What sources call related to films and series watched to the end.
  Future<List<TonightCandidate>> likeFinished() async {
    if (ProfileScope.isKids) return const [];
    final private = TonightTitles(
      titles: [for (final title in privateList.getAll()) title.title],
    );
    final finished = [
      for (final row in _latestRows())
        if (_isFinished(row) &&
            _plays(row.provider) &&
            !privateList.contains(row.contentUrl) &&
            !private.names.contains(tonightName(row.title)))
          row,
    ].take(_likeAmong).toList();
    if (finished.isEmpty) return const [];
    final from = tonightSeed(now()) % finished.length;
    final asked = [
      for (var i = 0; i < finished.length && i < _likeFrom; i++)
        finished[(from + i) % finished.length],
    ];
    final answers = await Future.wait([
      for (final row in asked)
        _quietly(() => detail(row.contentUrl, provider: row.provider)),
    ]);
    return [
      for (final (i, answer) in answers.indexed)
        for (final other in answer?.getOrNull()?.related ?? const [])
          _candidate(
            MovieEntity(
              externalId: other.externalId,
              title: other.title,
              description: other.description,
              slug: other.slug,
              url: other.contentUrl,
              provider: other.provider.isEmpty
                  ? asked[i].provider
                  : other.provider,
              thumbnail: other.thumbnail,
              year: other.year,
              rating: _score(other.rating),
              qualities: other.qualities,
              category: other.category,
            ),
            LikeReason(asked[i].title),
          ),
    ];
  }

  /// [title] with the year, score, genres and wide picture its own page has.
  Future<TonightCandidate?> learn(TonightCandidate title) async {
    final movie = title.movie;
    final answer = await _quietly(
      () => detail(
        movie.url,
        provider: movie.provider.isEmpty ? null : movie.provider,
      ),
    );
    final found = answer?.getOrNull();
    if (found == null) return null;
    if (_learnt.length >= _mostLearnt) _learnt.remove(_learnt.keys.first);
    _learnt[movie.url] = found;
    return _withLearnt(title);
  }

  TonightCandidate _candidate(
    MovieEntity movie,
    TonightReason reason, {
    TonightKind? kind,
    Set<String>? genres,
    bool onDevice = false,
  }) {
    final link = Catalogue.isId(movie.provider)
        ? catalogues.remembered(movie.provider, movie.url)
        : null;
    return _withLearnt(
      TonightCandidate(
        movie: movie,
        reason: reason,
        kind: TonightKind.of(movie.category) ?? kind,
        genres: genres,
        adult: _isAdult(movie.provider),
        onDevice: onDevice,
        alsoAt: {?link?.contentUrl},
      ),
    );
  }

  TonightCandidate _withLearnt(TonightCandidate title) {
    final found = _learnt[title.movie.url];
    if (found == null) return title;
    final genres = {...?title.genres, ...found.genres};
    return title.copyWith(
      movie: filledMovie(
        title.movie,
        MovieEntity(
          externalId: '',
          title: found.title,
          description: found.description,
          slug: '',
          url: title.movie.url,
          provider: title.movie.provider,
          thumbnail: found.thumbnail,
          banner: found.banner,
          year: found.year,
          rating: _score(found.score),
          qualities: null,
          category: '',
        ),
      ),
      kind:
          title.kind ??
          (found.isSerial ? TonightKind.series : TonightKind.film),
      genres: genres.isEmpty ? null : genres,
    );
  }

  TonightCandidate _downloaded(DownloadedTitle title) => _candidate(
    MovieEntity(
      externalId: '',
      title: title.title,
      description: title.snapshot?.description ?? '',
      slug: '',
      url: title.key,
      provider: title.provider,
      thumbnail: downloads.thumbnailOf(title.lead) ?? title.thumbnailUrl,
      year: title.snapshot?.year,
      rating: null,
      qualities: null,
      category: '',
    ),
    const OnDeviceReason(),
    kind: title.lead.isSerial ? TonightKind.series : TonightKind.film,
    genres: switch (title.snapshot?.genres) {
      final genres? when genres.isNotEmpty => genres.toSet(),
      _ => null,
    },
    onDevice: true,
  );

  static MovieEntity _brief(FavoriteEntity saved) => MovieEntity.brief(
    title: saved.title,
    url: saved.contentUrl,
    provider: saved.provider,
    thumbnail: saved.thumbnail,
  );

  static MovieEntity _from(MovieEntity movie, {required String provider}) =>
      MovieEntity(
        externalId: movie.externalId,
        title: movie.title,
        description: movie.description,
        slug: movie.slug,
        url: movie.url,
        provider: movie.provider.isEmpty ? provider : movie.provider,
        thumbnail: movie.thumbnail,
        banner: movie.banner,
        year: (movie.year ?? 0) > 0 ? movie.year : null,
        rating: _score(movie.rating),
        qualities: movie.qualities,
        category: movie.category,
        altTitles: movie.altTitles,
      );

  /// Out of ten. Zero is a source saying it does not know, and some count to
  /// a hundred.
  static double? _score(num? score) {
    if (score == null || score <= 0 || score > 100) return null;
    return score > 10 ? score / 10 : score.toDouble();
  }

  static Set<String>? _genreOfRail(String type, String label) =>
      type == 'genre' || TonightMood.among([label]).isNotEmpty ? {label} : null;

  static bool _isListOfTheirs(String key, String label) {
    final words = '$key $label'.toLowerCase();
    return const [
      'my list',
      'my_list',
      'mylist',
      'favorite',
      'favourite',
      'watchlist',
    ].any(words.contains);
  }

  DateTime? _since(int addedAt) {
    if (addedAt <= 0) return null;
    final at = DateTime.fromMillisecondsSinceEpoch(addedAt);
    return now().difference(at) >= _longSaved ? at : null;
  }

  static bool _isVideo(String provider) =>
      provider.contentMode == ContentMode.video;

  /// Opened by mistake, or looked at and left.
  static bool _barelyOpened(ContinueEntry entry) =>
      !entry.isUpNext &&
      entry.progress < 0.05 &&
      (!entry.item.isSerial || (entry.episode ?? 1) <= 1);

  List<HistoryItem> _videoRows() => [
    for (final row in history.visible(edition: edition))
      if (!isReading(row)) row,
  ];

  /// The newest row of each title, newest first.
  List<HistoryItem> _latestRows() {
    final seen = <String>{};
    return [
      for (final row in _videoRows())
        if (seen.add(row.contentUrl)) row,
    ];
  }

  static bool _isFinished(HistoryItem row) =>
      isOver(row) && (!row.isSerial || row.isFinale);

  bool _isAdult(String provider) {
    final info = providers.getProvider(provider);
    if (info != null) return info.nsfw;
    // With 18+ hidden the adult sources are not in the list at all, so one
    // that is missing cannot be vouched for.
    return !Catalogue.isId(provider);
  }

  bool _plays(String provider) {
    if (Catalogue.isId(provider)) return edition.full;
    final info = providers.getProvider(provider);
    if (info == null && providers.providers.isNotEmpty) return false;
    return !health.isDown(provider, key: info?.healthKey);
  }

  static Future<T?> _quietly<T>(Future<T> Function() ask) async {
    try {
      return await ask();
    } catch (_) {
      return null;
    }
  }
}
