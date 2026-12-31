import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/aniyomi/aniyomi_channel.dart';
import 'package:soplay/core/cloudstream/cloudstream_channel.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/manga/manga_channel.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_bridge.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/features/manga/data/models/manga_pages_model.dart';
import 'package:soplay/features/manga/domain/entities/manga_pages_entity.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/models/detail_model.dart';
import 'package:soplay/features/detail/data/models/media_resolve_model.dart';
import 'package:soplay/features/detail/data/models/playback_model.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'package:soplay/features/detail/domain/episode_seasons.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/sources/domain/source_failure.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';

class DetailRepositoryImpl implements DetailRepository {
  final DetailDataSource dataSource;
  final JsRuntimeService? jsRuntime;
  final HiveService? hive;
  final Edition edition;

  DetailRepositoryImpl(
    this.dataSource, {
    required this.mangayomi,
    this.jellyfin,
    this.stremio,
    this.archive,
    this.jsRuntime,
    this.hive,
    this.edition = Edition.app,
  });

  final MangayomiBridge mangayomi;
  final JellyfinBridge? jellyfin;
  final StremioBridge? stremio;
  final ArchiveBridge? archive;

  static const Duration _keepLoads = Duration(minutes: 5);
  static const int _maxLoads = 20;

  /// What the extension hosts answered lately. One `load()` holds both the
  /// details and the episodes, and the page asks for each in turn.
  final Map<String, _HostLoad> _loads = {};

  Future<Map<String, dynamic>> _load(
    String provider,
    String contentUrl,
    Future<Map<String, dynamic>> Function() ask, {
    required bool fresh,
  }) {
    final key = '$provider|$contentUrl';
    final kept = _loads[key];
    if (kept != null) {
      final at = kept.answeredAt;
      if (at == null ||
          (!fresh && DateTime.now().difference(at) < _keepLoads)) {
        return kept.answer;
      }
      _loads.remove(key);
    }
    final load = _HostLoad(ask());
    _loads[key] = load;
    if (_loads.length > _maxLoads) _loads.remove(_loads.keys.first);

    void drop() {
      if (identical(_loads[key], load)) _loads.remove(key);
    }

    load.answer.then((map) {
      load.answeredAt = DateTime.now();
      final episodes = map['episodes'];
      final complete = episodes is List && episodes.isNotEmpty;
      if (!complete || _hostError(map) != null) drop();
    }, onError: (Object _) => drop());
    return load.answer;
  }

  /// The reason the host gave, when it gave one.
  ///
  /// All three extension hosts put an `error` on the payload when they fail:
  /// the exception class and its message, or "no mirrors for this episode".
  /// Nothing read it, so every one of those became the same flat sentence.
  static String? _hostError(Map<dynamic, dynamic> map) {
    final raw = map['error'];
    if (raw is! String) return null;
    final text = raw.trim();
    return text.isEmpty ? null : text;
  }

  /// A host's detail payload as a result.
  ///
  /// A host that could not reach the source still answers with a map, holding
  /// only its `error`. That map is not empty, so it used to open as a title
  /// with no name, no poster and no chapters, which looks like a broken page
  /// rather than a source that failed. With no title, the reason is the answer.
  static Result<DetailEntity> _detailOf(Map<String, dynamic> map, String host) {
    final title = map['title'];
    final untitled = title is! String || title.trim().isEmpty;
    if (map.isEmpty || (untitled && _hostError(map) != null)) {
      return Failure(Exception(_hostError(map) ?? '$host: details not found'));
    }
    return Success(DetailModel.fromJson(map));
  }

  String? _resolveProvider(String? provider) {
    if (provider != null && provider.isNotEmpty) return provider;
    final fromHive = hive?.getCurrentProvider();
    if (fromHive != null && fromHive.isNotEmpty) return fromHive;
    return null;
  }

  static Failure<T> _notHere<T>() =>
      Failure(Exception('edition.unavailable'.tr()));

  @override
  Future<Result<DetailEntity>> getDetail(
    String contentUrl, {
    String? provider,
    bool fresh = false,
  }) async {
    final js = jsRuntime;
    final effective = _resolveProvider(provider);
    if (!edition.allowsProvider(effective)) return _notHere();
    if (effective != null && effective.startsWith('cs:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => CloudStreamChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _detailOf(map, 'CloudStream');
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('an:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => AniyomiChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _detailOf(map, 'Aniyomi');
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('mn:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => MangaChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _detailOf(map, 'Manga');
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('my:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => mangayomi.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _detailOf(map, 'Mangayomi');
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final jf = jellyfin;
    if (jf != null && effective != null && effective.startsWith('jf:')) {
      try {
        final map = await jf.load(JellyfinBridge.bare(effective), contentUrl);
        final err = _hostError(map);
        if (err != null) return Failure(Exception('Jellyfin: $err'));
        return Success(DetailModel.fromJson(map));
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final st = stremio;
    if (st != null && effective != null && effective.startsWith('st:')) {
      final map = await _load(
        effective,
        contentUrl,
        () => st.load(effective, contentUrl),
        fresh: fresh,
      );
      return _detailOf(map, 'Stremio');
    }
    final ia = archive;
    if (ia != null && effective != null && effective.startsWith('ia:')) {
      return _detailOf(await ia.load(contentUrl), ArchiveBridge.name);
    }
    if (js != null && effective != null) {
      try {
        final map = await js.tryGetDetail(effective, contentUrl);
        if (map != null) return Success(DetailModel.fromJson(map));
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    try {
      return Success(
        await dataSource.getDetail(contentUrl, provider: effective),
      );
    } on DioException catch (e) {
      return Failure(Exception(SourceFailure.requestText(e)));
    } catch (e) {
      return Failure(Exception(e.toString()));
    }
  }

  /// Maps an on-device host's `load()` payload to a playback result.
  ///
  /// The hosts set an `error` field when they produced a page but nothing
  /// playable — a Live TV response type they don't map, a torrent entry with
  /// neither a magnet nor a .torrent url, a source whose apk failed to link.
  /// (Torrent entries that *do* carry a link are playable now: the app embeds a
  /// torrent server.) Without reading it the caller just sees an
  /// empty episode list and shows a generic "no episodes", which is
  /// indistinguishable from a title that genuinely has none.
  Result<PlaybackModel> _playbackFrom(
    Map<String, dynamic> map,
    String label,
    String sort,
  ) {
    if (map.isEmpty) return Failure(Exception('$label: source unavailable'));
    final model = PlaybackModel.fromJson(map);
    if (model.episodes.isEmpty) {
      final err = map['error'];
      return Failure(
        Exception(
          err is String && err.isNotEmpty
              ? '$label: $err'
              : '$label: nothing to play',
        ),
      );
    }
    return Success(_applySort(model, sort));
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
    final js = jsRuntime;
    final effective = _resolveProvider(provider);
    if (!edition.allowsProvider(effective)) return _notHere();
    if (effective != null && effective.startsWith('cs:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => CloudStreamChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _playbackFrom(map, 'CloudStream', sort);
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('an:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => AniyomiChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _playbackFrom(map, 'Aniyomi', sort);
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('mn:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => MangaChannel.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _playbackFrom(map, 'Manga', sort);
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (effective != null && effective.startsWith('my:')) {
      try {
        final map = await _load(
          effective,
          contentUrl,
          () => mangayomi.load(effective.substring(3), contentUrl),
          fresh: fresh,
        );
        return _playbackFrom(map, 'Mangayomi', sort);
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final jf = jellyfin;
    if (jf != null && effective != null && effective.startsWith('jf:')) {
      try {
        final map = await jf.load(JellyfinBridge.bare(effective), contentUrl);
        return _playbackFrom(map, 'Jellyfin', sort);
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final st = stremio;
    if (st != null && effective != null && effective.startsWith('st:')) {
      final map = await _load(
        effective,
        contentUrl,
        () => st.load(effective, contentUrl),
        fresh: fresh,
      );
      return _playbackFrom(map, 'Stremio', sort);
    }
    final ia = archive;
    if (ia != null && effective != null && effective.startsWith('ia:')) {
      return _playbackFrom(await ia.load(contentUrl), ArchiveBridge.name, sort);
    }
    if (js != null && effective != null) {
      try {
        final map = await js.tryGetEpisodes(effective, contentUrl);
        if (map != null) {
          return Success(_applySort(PlaybackModel.fromJson(map), sort));
        }
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    try {
      final answer = await dataSource.getEpisodes(
        contentUrl,
        page: page,
        size: size,
        sort: sort,
        provider: effective,
      );
      if (answer.episodes.every((e) => e.season == null)) {
        return Success(answer);
      }
      return Success(
        await _wholeRun(
          answer,
          contentUrl,
          page: page,
          size: size,
          sort: sort,
          provider: effective,
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 501) {
        return Failure(Exception('detail.no_episodes'.tr()));
      }
      return Failure(Exception(SourceFailure.requestText(e)));
    } catch (e) {
      return Failure(Exception(e.toString()));
    }
  }

  @override
  Future<Result<MediaResolveEntity>> resolveMedia({
    required String ref,
    required String provider,
    String? lang,
  }) async {
    if (!edition.allowsProvider(provider)) return _notHere();
    if (provider.startsWith('cs:')) {
      try {
        final map = await CloudStreamChannel.loadLinks(
          provider.substring(3),
          ref,
        );
        final sources = map['videoSources'];
        if (map.isNotEmpty && sources is List && sources.isNotEmpty) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
        // The host already built a precise message — the exception class and
        // its text, or "the provider returned no mirrors" — and this threw it
        // away, so a plugin that crashed, a title with no mirrors and a WebView
        // sniff that timed out after sixty seconds were one sentence.
        return Failure(
          Exception(_hostError(map) ?? 'CloudStream: stream not found'),
        );
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[resolveMedia] CloudStream path failed: $e');
        }
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (provider.startsWith('an:')) {
      try {
        final map = await AniyomiChannel.loadLinks(provider.substring(3), ref);
        final sources = map['videoSources'];
        if (map.isNotEmpty && sources is List && sources.isNotEmpty) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
        return Failure(
          Exception(_hostError(map) ?? 'Aniyomi: stream not found'),
        );
      } catch (e) {
        if (kDebugMode) debugPrint('[resolveMedia] Aniyomi path failed: $e');
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (provider.startsWith('my:')) {
      try {
        final map = await mangayomi.loadLinks(provider.substring(3), ref);
        final sources = map['videoSources'];
        if (map.isNotEmpty && sources is List && sources.isNotEmpty) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
        return Failure(
          Exception(_hostError(map) ?? 'Mangayomi: stream not found'),
        );
      } catch (e) {
        if (kDebugMode) debugPrint('[resolveMedia] Mangayomi path failed: $e');
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final jf = jellyfin;
    if (jf != null && provider.startsWith('jf:')) {
      try {
        final map = await jf.loadLinks(JellyfinBridge.bare(provider), ref);
        final sources = map['videoSources'];
        if (sources is List && sources.isNotEmpty) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
        return Failure(
          Exception(_hostError(map) ?? 'Jellyfin: stream not found'),
        );
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final st = stremio;
    if (st != null && provider.startsWith('st:')) {
      try {
        final map = await st.loadLinks(provider, ref);
        final sources = map['videoSources'];
        if (sources is List && sources.isNotEmpty) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
        final reason = _hostError(map) ?? 'Stremio: stream not found';
        final links = map['externalLinks'];
        return Failure(
          links is List<ExternalLink> && links.isNotEmpty
              ? ExternalLinksException(reason, links)
              : Exception(reason),
        );
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    final ia = archive;
    if (ia != null && provider.startsWith('ia:')) {
      final map = await ia.loadLinks(ref);
      final sources = map['videoSources'];
      if (sources is List && sources.isNotEmpty) {
        return await _postProcess(MediaResolveModel.fromJson(map));
      }
      return Failure(
        Exception(_hostError(map) ?? '${ArchiveBridge.name}: stream not found'),
      );
    }
    final js = jsRuntime;
    if (js != null) {
      try {
        final map = await js.tryResolveMedia(
          provider: provider,
          ref: ref,
          lang: lang,
        );
        if (map != null) {
          return await _postProcess(MediaResolveModel.fromJson(map));
        }
      } catch (e) {
        if (kDebugMode) debugPrint('[resolveMedia] JS path failed: $e');
        return Failure(Exception(_normalizeJsError(e)));
      }
    }

    try {
      return await _postProcess(
        await dataSource.resolveMedia(ref: ref, provider: provider, lang: lang),
      );
    } on DioException catch (e) {
      final code = e.response?.statusCode;
      if (code == 422) {
        // The backend says WHY a title cannot be resolved, and this used to
        // discard the whole body and answer with one technical sentence in one
        // language. A source that has moved a title into its own app, a page
        // that never had a player and a serial resolved as a film are three
        // different situations with three different next steps, and only the
        // reason can tell them apart. The code arrives at the head of the
        // message because the API's error handler forwards only `message`.
        final notice =
            SourceNotice.read(_noticeFrom(e)) ??
            SourceNotice.read(_messageFrom(e));
        if (notice != null) {
          return Failure(
            SourceNoticeException(
              notice,
              providerNotice: _providerNoticeFrom(e),
            ),
          );
        }
        return Failure(Exception('player.fault.resolve_failed'.tr()));
      }
      if (code == 501) {
        return Failure(Exception('detail.no_playable_source'.tr()));
      }
      return Failure(Exception(SourceFailure.requestText(e)));
    } catch (e) {
      return Failure(Exception(e.toString()));
    }
  }

  @override
  Future<Result<MangaPagesEntity>> getPages({
    required String ref,
    required String provider,
  }) async {
    if (!edition.allowsProvider(provider)) return _notHere();
    if (provider.startsWith('mn:')) {
      try {
        final map = await MangaChannel.pageList(provider.substring(3), ref);
        if (_hasReadableContent(map)) {
          return Success(MangaPagesModel.fromJson(map));
        }
        return Failure(Exception('manga.no_pages'.tr()));
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    if (provider.startsWith('my:')) {
      try {
        final map = await mangayomi.pageList(provider.substring(3), ref);
        if (_hasReadableContent(map)) {
          return Success(MangaPagesModel.fromJson(map));
        }
        return Failure(Exception('manga.no_pages'.tr()));
      } catch (e) {
        return Failure(Exception(_normalizeJsError(e)));
      }
    }
    return Failure(Exception('detail.failed_resolve_pages'.tr()));
  }

  /// Whether a host's chapter payload has anything the reader can show.
  ///
  /// A comic chapter is a list of page images; a novel chapter is one HTML
  /// document with `pages: []`. Requiring pages turned every novel chapter into
  /// "no pages found" before the reader — which renders `html` as prose — ever
  /// saw it.
  static bool _hasReadableContent(Map<String, dynamic> map) {
    if (map.isEmpty) return false;
    final pages = map['pages'];
    if (pages is List && pages.isNotEmpty) return true;
    final html = map['html'];
    return html is String && html.trim().isNotEmpty;
  }

  /// The single place a resolved media object is finished before it leaves the
  /// repository.
  ///
  /// Trivial today. It is a hook, and the reason every caller `await`s it
  /// rather than returning the future is that all five call sites sit inside a
  /// `try` whose `catch` is what turns a provider failure into a `Failure` the
  /// player can draw a "Try again" screen for. A future returned unawaited
  /// escapes that catch, so the first time this does real work its errors would
  /// surface as an unhandled async throw instead — far from here, and with no
  /// error screen.
  Future<Result<MediaResolveEntity>> _postProcess(
    MediaResolveEntity media,
  ) async {
    return Success(media);
  }

  /// The most episodes the server hands over at once.
  static const int _fullPage = 500;

  /// Every page of a run with seasons, as one. The server numbers episodes
  /// within their season, and only the whole run tells how to number it on.
  Future<PlaybackModel> _wholeRun(
    PlaybackModel answer,
    String contentUrl, {
    required int page,
    required int size,
    required String sort,
    String? provider,
  }) async {
    var episodes = answer.episodes;
    if (page != 1 || answer.totalPages > 1) {
      episodes = [];
      var last = 1;
      for (var at = 1; at <= last; at++) {
        final next = await dataSource.getEpisodes(
          contentUrl,
          page: at,
          size: _fullPage,
          sort: 'asc',
          provider: provider,
        );
        if (next.episodes.isEmpty) break;
        episodes.addAll(next.episodes);
        last = next.totalPages;
      }
    }
    return _applySort(
      answer.copyWithEpisodes(
        episodes,
        page: 1,
        size: size,
        total: episodes.length,
        totalPages: 1,
        sort: sort,
      ),
      sort,
    );
  }

  PlaybackModel _applySort(PlaybackModel model, String sort) {
    // Sorts IN PLACE, so it can only run on a list we know is growable. Models
    // built from a const/unmodifiable `episodes` would otherwise throw
    // "Cannot modify an unmodifiable list" here rather than at construction,
    // far from the cause.
    // Copy before sorting: `sort` mutates in place and throws
    // "Cannot modify an unmodifiable list" on a const/fixed-length list, which
    // several of the host adapters can legitimately produce.
    // Numbered by season first: two seasons that both start at 1 would
    // otherwise sort into each other here.
    final eps = EpisodeSeasons.number(model.episodes).toList();
    if (eps.length < 2) return model.copyWithEpisodes(eps);
    final desc = sort.toLowerCase() == 'desc';
    final orig = Map<Object?, int>.identity();
    for (var i = 0; i < eps.length; i++) {
      orig[eps[i]] = i;
    }
    eps.sort((a, b) {
      var c = a.episode.compareTo(b.episode);
      if (c == 0) c = (orig[a] ?? 0).compareTo(orig[b] ?? 0);
      return desc ? -c : c;
    });
    return model.copyWithEpisodes(eps);
  }

  /// The engine's or the source's own words, said in the viewer's language.
  ///
  /// These three were Uzbek string literals, so every viewer read them in
  /// Uzbek whatever language the app was in. The keys already existed in all
  /// fifteen locales; only the call site was missing.
  String _normalizeJsError(Object error) {
    final raw = error.toString();
    if (raw.contains('no playable source')) {
      return 'detail.no_playable_source'.tr();
    }
    // The device still holds an older copy of the source's code, so the
    // reference it minted is one the current code cannot read.
    if (raw.contains('Invalid mediaRef')) {
      return 'sources.fail_outdated'.tr();
    }
    if (raw.contains('No servers found')) return 'player.fault.no_source'.tr();
    return raw.replaceFirst('Exception: ', '');
  }

  /// The reason code an error body names in a field of its own, for the day the
  /// API's error handler forwards one. Until then it is absent and the code is
  /// read out of the message instead.
  String? _noticeFrom(DioException e) {
    final data = e.response?.data;
    if (data is! Map) return null;
    for (final key in const ['noticeCode', 'playableReason', 'code']) {
      final raw = data[key];
      if (raw is String && raw.isNotEmpty) return raw;
    }
    return null;
  }

  /// The site's own notice, when the body carries it — for a log, never for the
  /// viewer. See [SourceNoticeException.providerNotice].
  String? _providerNoticeFrom(DioException e) {
    final data = e.response?.data;
    final raw = data is Map ? data['providerNotice'] : null;
    return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
  }

  /// The body is a plain string for a 502 page or a Cloudflare challenge.
  String? _messageFrom(DioException e) {
    final data = e.response?.data;
    final said = data is Map ? data['message'] : null;
    return said is String ? said : null;
  }
}

class _HostLoad {
  _HostLoad(this.answer);

  final Future<Map<String, dynamic>> answer;

  /// Null while the host is still working on it.
  DateTime? answeredAt;
}
