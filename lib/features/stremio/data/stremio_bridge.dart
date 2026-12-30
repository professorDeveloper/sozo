import 'dart:async';
import 'dart:math';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/data/stremio_streams.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_defaults.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

/// What to tell someone about a failed request to an addon.
String stremioErrorText(Object error, String Function(String key) label) {
  if (error is! StremioException) return label('general.error');
  return switch (error.kind) {
    StremioErrorKind.invalidUrl => label('stremio.error_invalid_url'),
    StremioErrorKind.insecure => label('stremio.error_insecure'),
    StremioErrorKind.unreachable => label('stremio.error_unreachable'),
    StremioErrorKind.timeout => label('stremio.error_timeout'),
    StremioErrorKind.notAddon => label('stremio.error_not_addon'),
    StremioErrorKind.notFound => label('stremio.error_not_found'),
    StremioErrorKind.server =>
      error.status == null
          ? label('stremio.error_server')
          : '${label('stremio.error_server')} (${error.status})',
  };
}

/// Translates Stremio addons into the JSON shapes the on-device hosts emit
/// (see `JellyfinBridge`), so `st:` rides the same repository branches. It is
/// all Dart and plain http, so it works on every platform, iPhone included.
///
/// Every addon with a catalogue or with streams is a source. Playing a title
/// asks all enabled stream addons at once, the source's own answers first.
class StremioBridge {
  StremioBridge({
    required this.client,
    required this.store,
    Future<String?> Function(String videoId)? youtube,
    this.torrents = _no,
    this.playsMatroska = _yes,
    this.adultAllowed = _no,
    this.onPrivateLink,
    String Function(String key)? label,
    DateTime Function()? now,
    this.rowGrace = const Duration(seconds: 5),
    this.streamGrace = const Duration(seconds: 4),
    this.subtitleGrace = const Duration(seconds: 3),
  }) : _youtube = youtube ?? ((_) async => null),
       _label = label ?? ((k) => k.tr()),
       _now = now ?? DateTime.now;

  static bool _no() => false;
  static bool _yes() => true;

  final StremioClient client;
  final StremioAddonStore store;

  /// A YouTube id to something the player opens, or null.
  final Future<String?> Function(String videoId) _youtube;

  /// Whether this platform has the torrent engine.
  final bool Function() torrents;
  final bool Function() playsMatroska;
  final bool Function() adultAllowed;

  /// Told about every link a configured addon hands out, before it is used:
  /// such links often carry the person's key and must stay out of the log.
  final void Function(String url)? onPrivateLink;

  final String Function(String key) _label;
  final DateTime Function() _now;

  /// How long the rest may take once the first answer is in.
  final Duration rowGrace;
  final Duration streamGrace;
  final Duration subtitleGrace;

  static const int _maxRows = 24;
  static const int _atOnce = 6;
  static const int _maxStreamsPerAddon = 40;

  static const Set<String> _imdbTypes = {'movie', 'series'};
  static final RegExp _imdbId = RegExp(r'^tt\d+$');
  static final RegExp _youtubeVideo = RegExp(r'^yt_id:[^:]+:([\w-]{11})$');

  final Map<String, _Cursor> _cursors = {};
  final Map<String, Map<String, dynamic>> _previews = {};
  final Set<String> _refreshed = {};

  static String bare(String providerId) =>
      providerId.startsWith(StremioAddon.prefix)
      ? providerId.substring(StremioAddon.prefix.length)
      : providerId;

  String describe(Object error) => stremioErrorText(error, _label);

  bool _allowed(StremioAddon a) =>
      !kStoreEdition && a.enabled && (!a.manifest.adult || adultAllowed());

  List<StremioAddon> get _enabled => [
    for (final a in store.addons())
      if (_allowed(a)) a,
  ];

  StremioAddon? _addon(String id) {
    final a = store.byId(id);
    return a != null && _allowed(a) ? a : null;
  }

  Map<String, dynamic> _missing(String id) => {
    'provider': '${StremioAddon.prefix}${bare(id)}',
    'items': const <Map<String, dynamic>>[],
    'sections': const <Map<String, dynamic>>[],
    'videoSources': const <Map<String, dynamic>>[],
    'error': _label('stremio.error_addon_removed'),
  };

  // --- sources -------------------------------------------------------------

  static bool servesImdb(StremioManifest m) =>
      _imdbTypes.any((type) => m.accepts('stream', type, 'tt0000001'));

  /// Whether the addon has something to browse or to play. One that only has
  /// subtitles or title pages helps the others instead.
  static bool isSource(StremioManifest m) =>
      m.catalogs.any((c) => c.browsable || c.searchable) || servesImdb(m);

  /// Whether titles opened from [a] can play: from the addon itself, or from
  /// another one that answers for the same ids.
  bool canPlay(StremioAddon a) {
    final m = a.manifest;
    if (m.offers('stream')) return true;
    final ids = m.offers('meta') ? m.prefixesOf('meta') : m.idPrefixes;
    // Ids of its own and pages of its own: the videos come with the page.
    if (m.offers('meta') && !ids.any(_sharedPrefixes.contains)) return true;
    final types = {for (final c in m.catalogs) c.type};
    return _enabled.any((other) {
      final o = other.manifest;
      if (other.id == a.id || !o.offers('stream')) return false;
      final accepts = o.typesOf('stream');
      if (accepts.isNotEmpty && !types.any(accepts.contains)) return false;
      final prefixes = o.prefixesOf('stream');
      return prefixes.isEmpty ||
          ids.isEmpty ||
          prefixes.any(
            (p) => ids.any((i) => i.startsWith(p) || p.startsWith(i)),
          );
    });
  }

  static const Set<String> _sharedPrefixes = {
    'tt',
    'tmdb:',
    'tmdb',
    'kitsu',
    'kitsu:',
  };

  List<Map<String, dynamic>> listProviders() => [
    for (final a in _enabled)
      if (isSource(a.manifest))
        {
          'id': a.providerId,
          'name': a.name,
          'lang': 'all',
          'baseUrl': 'https://${a.host}',
          'icon': _image(a, a.manifest.logo) ?? StremioDefaults.icon,
          'repo': a.host,
          'mode': 'client',
          'group': 'stremio',
          'browseOnly': !canPlay(a),
          'nsfw': a.manifest.adult,
        },
  ];

  /// The catalogues behind a source: its own, or Cinemeta's for an addon that
  /// has streams for IMDb titles but no titles to show ([forSearch]: none that
  /// can be searched).
  ({StremioAddon owner, List<StremioCatalog> catalogs}) _shelf(
    StremioAddon a, {
    bool forSearch = false,
  }) {
    bool fits(StremioCatalog c) => forSearch ? c.searchable : c.browsable;
    final own = a.manifest.catalogs.where(fits).toList();
    if (own.isNotEmpty || !servesImdb(a.manifest)) {
      return (owner: a, catalogs: own);
    }
    final cinemeta = _cinemeta;
    return (
      owner: cinemeta,
      catalogs: [
        for (final c in cinemeta.manifest.catalogs)
          if (fits(c) && a.manifest.accepts('stream', c.type, 'tt0000001')) c,
      ],
    );
  }

  StremioAddon get _cinemeta =>
      _addon(StremioDefaults.cinemetaId) ?? StremioDefaults.cinemeta;

  // --- cards ---------------------------------------------------------------

  String? _image(StremioAddon owner, Object? url, [String? id]) {
    final text = jsonText(url);
    if (text == null || !text.startsWith(RegExp('https?://'))) return null;
    if (!owner.exposes(text)) return text;
    return id != null && _imdbId.hasMatch(id)
        ? 'https://images.metahub.space/poster/small/$id/img'
        : null;
  }

  static int? _year(Map<String, dynamic> meta) {
    for (final key in const ['releaseInfo', 'year', 'released']) {
      final m = RegExp(r'(?:19|20)\d{2}').firstMatch('${meta[key] ?? ''}');
      if (m != null) return int.parse(m.group(0)!);
    }
    return null;
  }

  Map<String, dynamic>? _card(
    StremioAddon a,
    StremioAddon owner,
    Map<String, dynamic> meta,
    String catalogType,
  ) {
    final id = jsonText(meta['id']) ?? jsonText(meta['imdb_id']);
    final name = jsonText(meta['name']);
    if (id == null || name == null) return null;
    final type = jsonText(meta['type']) ?? catalogType;
    final contentUrl = StremioRef(type, id).encode();
    _previews.remove(contentUrl);
    _previews[contentUrl] = meta;
    while (_previews.length > 400) {
      _previews.remove(_previews.keys.first);
    }
    final rating = num.tryParse(jsonText(meta['imdbRating']) ?? '');
    return {
      'provider': a.providerId,
      'externalId': id,
      'title': _plain(name),
      'description': _plain(jsonText(meta['description']) ?? ''),
      'slug': contentUrl,
      'contentUrl': contentUrl,
      'thumbnail': _image(owner, meta['poster'], id),
      'banner': _image(owner, meta['background']),
      'year': _year(meta),
      if (rating != null) 'rating': rating.round(),
      'type': switch (type) {
        'movie' => 'Movie',
        'series' => 'Series',
        _ => type,
      },
    };
  }

  List<Map<String, dynamic>> _cards(
    StremioAddon a,
    StremioAddon owner,
    Iterable<(String, Map<String, dynamic>)> metas,
  ) {
    final seen = <String>{};
    return [
      for (final (type, meta) in metas)
        if (_card(a, owner, meta, type) case final c?)
          if (seen.add(c['contentUrl'] as String)) c,
    ];
  }

  String _typeLabel(String type) => switch (type) {
    'movie' => _label('search.movies'),
    'series' => _label('search.series'),
    'channel' => _label('live_tv.channels'),
    'tv' => 'TV',
    _ => type.isEmpty ? type : type[0].toUpperCase() + type.substring(1),
  };

  String _rowTitle(StremioCatalog c, List<StremioCatalog> all) {
    if (c.name.isEmpty) return _typeLabel(c.type);
    final twins = all.where((o) => o.name == c.name && o.type != c.type);
    return twins.isEmpty ? c.name : '${c.name} · ${_typeLabel(c.type)}';
  }

  static String _slug(StremioCatalog c) =>
      'cat:${Uri.encodeComponent(c.type)}/${Uri.encodeComponent(c.id)}';

  // --- home ----------------------------------------------------------------

  Future<Map<String, dynamic>> getMainPage(String id) async {
    final a = _addon(id);
    if (a == null) return _missing(id);
    _refreshOnce(a);
    final shelf = _shelf(a);
    final catalogs = shelf.catalogs.take(_maxRows).toList();
    final rows = List<List<Map<String, dynamic>>?>.filled(
      catalogs.length,
      null,
    );
    final first = Completer<void>();
    Object? failure;

    var next = 0;
    Future<void> worker() async {
      while (next < catalogs.length) {
        final i = next++;
        final c = catalogs[i];
        try {
          final page = await _page(shelf.owner, c, page: 1);
          rows[i] = _cards(a, shelf.owner, [
            for (final m in page.metas) (c.type, m),
          ]);
          if (rows[i]!.isNotEmpty && !first.isCompleted) first.complete();
        } catch (e) {
          failure ??= e;
        }
      }
    }

    await _settle(
      Future.wait([for (var i = 0; i < _atOnce; i++) worker()]),
      first.future,
      rowGrace,
    );

    final shown = [
      for (var i = 0; i < catalogs.length; i++)
        if (rows[i] case final cards? when cards.isNotEmpty)
          (catalogs[i], cards),
    ];
    return {
      'provider': a.providerId,
      'banner': [
        for (final (_, cards) in shown.take(4))
          ...cards.where((c) => c['banner'] != null).take(3),
      ].take(10).toList(),
      'sections': [
        for (final (c, cards) in shown)
          {
            'key': 'st-${c.type}-${c.id}',
            'label': _rowTitle(c, catalogs),
            'viewAll': {'type': 'st', 'slug': _slug(c)},
            'items': cards.take(30).toList(),
          },
      ],
      if (shown.isEmpty)
        'error': failure == null
            ? _label('stremio.empty_catalogues')
            : describe(failure!),
    };
  }

  /// Waits for [all], but no longer than [grace] past the [first] answer.
  static Future<void> _settle(
    Future<void> all,
    Future<void> first,
    Duration grace,
  ) {
    final done = Completer<void>();
    Timer? timer;
    void finish() {
      timer?.cancel();
      if (!done.isCompleted) done.complete();
    }

    all.whenComplete(finish);
    first.then((_) {
      if (!done.isCompleted) timer = Timer(grace, finish);
    });
    return done.future;
  }

  /// A manifest changes its catalogues over time; the copy saved at install
  /// is renewed once per run, quietly.
  void _refreshOnce(StremioAddon a) {
    if (!_refreshed.add(a.id)) return;
    unawaited(reload(a.id).then((_) {}, onError: (Object _) {}));
  }

  /// Fetches the manifest again. Throws [StremioException] when it cannot.
  Future<StremioAddon?> reload(String id) async {
    final a = store.byId(id);
    if (a == null) return null;
    final manifest = await client.manifest(a.manifestUrl);
    final now = store.byId(id);
    if (now == null ||
        now.manifestUrl != a.manifestUrl ||
        manifest.id != a.manifest.id) {
      return now;
    }
    if (mapEquals(_flat(manifest), _flat(now.manifest))) return now;
    return store.add(a.manifestUrl, manifest);
  }

  static Map<String, String> _flat(StremioManifest m) => {
    for (final e in m.toJson().entries) e.key: '${e.value}',
  };

  // --- lists ---------------------------------------------------------------

  /// One page of a catalogue. `skip` counts what the earlier pages really
  /// held: addons are asked for 100 at a time by convention, and Cinemeta
  /// itself answers with 50.
  Future<({List<Map<String, dynamic>> metas, bool more})> _page(
    StremioAddon owner,
    StremioCatalog c, {
    required int page,
    String? genre,
    String? search,
  }) async {
    if (page > 1 && !c.paged) return (metas: _none, more: false);
    final key = '${owner.id}|${c.type}|${c.id}|$genre|$search';
    final cursor = _cursors[key] ??= _Cursor();
    if (_cursors.length > 200) _cursors.remove(_cursors.keys.first);
    final res = await client.catalog(
      owner,
      c,
      genre: genre,
      search: search,
      skip: cursor.skipFor(page),
    );
    final fresh = cursor.record(page, res.metas);
    return (
      metas: fresh ? res.metas : _none,
      more:
          fresh &&
          c.paged &&
          res.metas.isNotEmpty &&
          (res.hasMore ?? (search == null || res.metas.length >= 50)),
    );
  }

  static const List<Map<String, dynamic>> _none = [];

  /// A "see all" page. Slugs: `cat:<type>/<id>` and `genre:<name>`.
  Future<Map<String, dynamic>> getSection(
    String id,
    String slug, {
    int page = 1,
  }) async {
    final a = _addon(id);
    if (a == null) return {..._missing(id), 'page': page, 'totalPages': page};
    final shelf = _shelf(a);
    final genre = slug.startsWith('genre:') ? slug.substring(6) : null;
    final List<StremioCatalog> catalogs;
    if (genre == null) {
      catalogs = shelf.catalogs.where((c) => _slug(c) == slug).take(1).toList();
    } else {
      // One catalogue per type is enough: the others are the same titles in
      // another order.
      final byType = <String, StremioCatalog>{};
      for (final c in shelf.catalogs) {
        if (c.genres.contains(genre)) byType.putIfAbsent(c.type, () => c);
      }
      catalogs = byType.values.toList();
    }
    final res = await _merged(shelf.owner, catalogs, page, genre: genre);
    return {
      'provider': a.providerId,
      'items': _cards(a, shelf.owner, res.metas),
      'page': page,
      'totalPages': res.more ? page + 1 : page,
    };
  }

  Future<Map<String, dynamic>> search(
    String id,
    String query, {
    int page = 1,
  }) async {
    final a = _addon(id);
    if (a == null) return _missing(id);
    final shelf = _shelf(a, forSearch: true);
    Map<String, dynamic> answer(
      List<Map<String, dynamic>> items, {
      bool more = false,
      String? error,
    }) => {
      'provider': a.providerId,
      'items': items,
      'query': query,
      'page': page,
      'totalPages': more ? page + 1 : page,
      'error': ?error,
    };
    if (shelf.catalogs.isEmpty) {
      return answer(const [], error: _label('stremio.error_no_search'));
    }
    try {
      final res = await _merged(
        shelf.owner,
        shelf.catalogs.take(8).toList(),
        page,
        search: query,
      );
      return answer(_cards(a, shelf.owner, res.metas), more: res.more);
    } catch (e) {
      return answer(const [], error: describe(e));
    }
  }

  /// Several catalogues as one list, taking turns so films do not push every
  /// series off the first screen. One that fails is left out; it throws only
  /// when none answered.
  Future<({List<(String, Map<String, dynamic>)> metas, bool more})> _merged(
    StremioAddon owner,
    List<StremioCatalog> catalogs,
    int page, {
    String? genre,
    String? search,
  }) async {
    Object? failure;
    final pages = await Future.wait([
      for (final c in catalogs)
        _page(
          owner,
          c,
          page: page,
          genre: genre,
          search: search,
        ).then<({List<Map<String, dynamic>> metas, bool more})?>(
          (p) => p,
          onError: (Object e) {
            failure ??= e;
            return null;
          },
        ),
    ]);
    if (failure != null && pages.every((p) => p == null)) throw failure!;
    final longest = pages.fold(0, (n, p) => max(n, p?.metas.length ?? 0));
    return (
      metas: [
        for (var i = 0; i < longest; i++)
          for (var c = 0; c < catalogs.length; c++)
            if (pages[c] case final p? when i < p.metas.length)
              (catalogs[c].type, p.metas[i]),
      ],
      more: pages.any((p) => p?.more ?? false),
    );
  }

  /// In the `GenreModel` shape. Years are left out: Cinemeta lists a hundred
  /// of them under the same argument.
  Future<List<Map<String, dynamic>>> genres(String id) async {
    final a = _addon(id);
    if (a == null) return const [];
    final names = {
      for (final c in _shelf(a).catalogs)
        for (final g in c.genres)
          if (!RegExp(r'^\d{4}$').hasMatch(g)) g,
    };
    return [
      for (final g in names.take(80))
        {
          'provider': a.providerId,
          'slug': g,
          'name': g,
          'url': '',
          'image': '',
        },
    ];
  }

  // --- detail --------------------------------------------------------------

  Future<Map<String, dynamic>> load(String id, String contentUrl) async {
    final a = _addon(id);
    if (a == null) return _missing(id);
    Map<String, dynamic> failed(String text) => {
      'provider': a.providerId,
      'contentUrl': contentUrl,
      'episodes': const [],
      'error': text,
    };
    final ref = StremioRef.parse(contentUrl);
    if (ref == null) return failed(_label('stremio.error_no_title'));
    try {
      final found = await _meta(a, ref);
      final preview = _previews[StremioRef(ref.type, ref.metaId).encode()];
      final meta = found?.meta ?? preview;
      if (meta == null) return failed(_label('stremio.error_no_title'));
      return _detail(a, found?.owner ?? a, ref, meta);
    } catch (e) {
      return failed(describe(e));
    }
  }

  /// The title's page: from its own addon, else from any other that knows the
  /// id, else from Cinemeta when it is an IMDb one.
  Future<({StremioAddon owner, Map<String, dynamic> meta})?> _meta(
    StremioAddon a,
    StremioRef ref,
  ) async {
    Object? failure;
    Future<({StremioAddon owner, Map<String, dynamic> meta})?> ask(
      StremioAddon owner,
    ) async {
      try {
        final meta = await client.meta(owner, ref.type, ref.metaId);
        return meta == null ? null : (owner: owner, meta: meta);
      } catch (e) {
        failure ??= e;
        return null;
      }
    }

    bool knows(StremioAddon x) =>
        x.manifest.accepts('meta', ref.type, ref.metaId);
    if (knows(a)) {
      final own = await ask(a);
      if (own != null) return own;
    }
    final others = [
      for (final x in _enabled)
        if (x.id != a.id && knows(x)) x,
    ];
    if (knows(StremioDefaults.cinemeta) &&
        ![a, ...others].any((x) => x.id == StremioDefaults.cinemetaId)) {
      others.add(StremioDefaults.cinemeta);
    }
    for (final answer in await Future.wait(others.take(4).map(ask))) {
      if (answer != null) return answer;
    }
    if (failure != null) throw failure!;
    return null;
  }

  Map<String, dynamic> _detail(
    StremioAddon a,
    StremioAddon owner,
    StremioRef ref,
    Map<String, dynamic> meta,
  ) {
    final videos = jsonMaps(meta['videos']);
    final live = _isLive(ref, meta);
    final serial =
        !live &&
        (ref.type == 'series' ||
            videos.length > 1 ||
            ref.type != 'movie' && videos.isNotEmpty);
    final hints = jsonMap(meta['behaviorHints']) ?? const {};
    final only = live
        ? null
        : jsonText(hints['defaultVideoId']) ??
              (videos.length == 1 ? jsonText(videos.first['id']) : null);
    final poster = _image(owner, meta['poster'], ref.metaId)?.replaceFirst(
      'metahub.space/poster/small/',
      'metahub.space/poster/medium/',
    );
    final title = _plain(jsonText(meta['name']) ?? '');
    return {
      'provider': a.providerId,
      'contentId': ref.metaId,
      'contentUrl': StremioRef(ref.type, ref.metaId).encode(),
      'title': title,
      'description': _plain(jsonText(meta['description']) ?? ''),
      'thumbnail': poster,
      'banner': _image(owner, meta['background']),
      'year': _year(meta),
      'duration': ?jsonText(meta['runtime']),
      'country': ?_names(meta['country']).firstOrNull,
      'director': ?_joined(
        _names(meta['director']).followedBy(_linked(meta, 'director')),
      ),
      'genres': {
        ..._names(meta['genres'] ?? meta['genre']),
        ..._linked(meta, 'genre'),
      }.toList(),
      'type': serial ? 'Series' : 'Movie',
      'isSerial': serial,
      'cast': [
        for (final name in {
          ..._names(meta['cast']),
          ..._linked(meta, 'cast'),
          ..._linked(meta, 'actor'),
        }.take(20))
          {'id': '', 'name': name, 'image': ''},
      ],
      'related': const [],
      'episodes': serial
          ? _episodes(owner, ref, videos)
          : [
              {
                'episode': 1,
                'label': title,
                'mediaRef': StremioRef(
                  ref.type,
                  ref.metaId,
                  only == ref.metaId ? null : only,
                ).encode(),
                'runtime': ?jsonText(meta['runtime']),
              },
            ],
      if (_trailer(meta) case final id?)
        'extra': {
          'trailer': {'youtubeId': id},
        },
    };
  }

  static bool _isLive(StremioRef ref, Map<String, dynamic>? meta) =>
      ref.type == 'tv' || jsonMap(meta?['behaviorHints'])?['isLive'] == true;

  List<Map<String, dynamic>> _episodes(
    StremioAddon owner,
    StremioRef ref,
    List<Map<String, dynamic>> videos,
  ) {
    final now = _now();
    var list = [
      for (final v in videos)
        if (jsonText(v['id']) != null && _isOut(v, now)) v,
    ];
    final numbered = list.every(
      (v) => jsonInt(v['episode'] ?? v['number']) != null,
    );
    if (!numbered) {
      // A channel lists its newest upload first. Counting from the oldest
      // keeps an upload's number when the next one arrives.
      final dates = [for (final v in list) _date(v)];
      if (dates.every((d) => d != null)) {
        final order = [for (var i = 0; i < list.length; i++) i]
          ..sort((x, y) {
            final byDate = dates[x]!.compareTo(dates[y]!);
            return byDate != 0 ? byDate : y.compareTo(x);
          });
        list = [for (final i in order) list[i]];
      }
    }
    return [
      for (var i = 0; i < list.length; i++)
        {
          'episode': numbered
              ? jsonInt(list[i]['episode'] ?? list[i]['number'])
              : i + 1,
          if (numbered) 'season': ?jsonInt(list[i]['season']),
          'label': _plain(
            jsonText(list[i]['title']) ?? jsonText(list[i]['name']) ?? '',
          ),
          'mediaRef': StremioRef(
            ref.type,
            ref.metaId,
            jsonText(list[i]['id']),
          ).encode(),
          'image': ?_image(owner, list[i]['thumbnail']),
          'overview': ?jsonText(list[i]['overview'] ?? list[i]['description']),
          'runtime': ?jsonText(list[i]['runtime']),
          'airdate': ?_date(list[i])?.toIso8601String().substring(0, 10),
        },
    ];
  }

  static DateTime? _date(Map<String, dynamic> v) =>
      DateTime.tryParse(jsonText(v['released'] ?? v['firstAired']) ?? '');

  static bool _isOut(Map<String, dynamic> v, DateTime now) {
    if (v['available'] == true || jsonMaps(v['streams']).isNotEmpty) {
      return true;
    }
    final date = _date(v);
    return date == null || !date.isAfter(now);
  }

  static List<String> _names(Object? raw) => [
    if (raw is List)
      for (final e in raw) ?_plainOrNull(jsonText(e))
    else
      ?_plainOrNull(jsonText(raw)),
  ];

  static Iterable<String> _linked(
    Map<String, dynamic> meta,
    String category,
  ) => [
    for (final l in jsonMaps(meta['links']))
      if ((jsonText(l['category']) ?? '').toLowerCase().startsWith(category))
        ?_plainOrNull(jsonText(l['name'])),
  ];

  static String? _joined(Iterable<String> names) {
    final list = names.toSet().take(3);
    return list.isEmpty ? null : list.join(', ');
  }

  static String? _plainOrNull(String? text) =>
      text == null ? null : _plain(text);

  /// Cinemeta sends some names with HTML entities in them.
  static String _plain(String text) => !text.contains('&')
      ? text
      : text
            .replaceAll('&apos;', "'")
            .replaceAll('&#39;', "'")
            .replaceAll('&#x27;', "'")
            .replaceAll('&quot;', '"')
            .replaceAll('&lt;', '<')
            .replaceAll('&gt;', '>')
            .replaceAll('&amp;', '&');

  static String? _trailer(Map<String, dynamic> meta) {
    for (final t in jsonMaps(meta['trailerStreams'])) {
      final id = jsonText(t['ytId']);
      if (id != null) return id;
    }
    for (final t in jsonMaps(meta['trailers'])) {
      final id = jsonText(t['source']) ?? jsonText(t['ytId']);
      if (id != null) return id;
    }
    return null;
  }

  // --- playback ------------------------------------------------------------

  Future<Map<String, dynamic>> loadLinks(String id, String mediaRef) async {
    final a = _addon(id);
    if (a == null) return _missing(id);
    final ref = StremioRef.parse(mediaRef);
    if (ref == null) {
      return {
        'videoSources': const [],
        'error': _label('stremio.error_no_title'),
      };
    }

    final asked = <StremioAddon>[
      for (final x in [a, ..._enabled.where((x) => x.id != a.id)])
        if (x.manifest.accepts('stream', ref.type, ref.streamId)) x,
    ];
    final answers = List<List<StremioStream>?>.filled(asked.length, null);
    final embedded = <StremioStream>[
      if (_youtubeVideo.firstMatch(ref.streamId)?.group(1) case final yt?)
        ?StremioStream.parse({'ytId': yt}),
    ];
    final first = Completer<void>();
    final youtube = <String, Future<String?>>{};
    Object? failure;
    void ready() {
      if (!first.isCompleted) first.complete();
    }

    void check(List<StremioStream> streams) {
      for (final s in streams) {
        if (s.kind != StremioStreamKind.youtube) {
          if (_canPlay(s)) ready();
        } else if (youtube.length < 3) {
          (youtube[s.target] ??= _fromYoutube(s.target)).then((url) {
            if (url != null) ready();
          });
        }
      }
    }

    check(embedded);
    final subtitles = _subtitles(ref);
    await _settle(
      Future.wait([
        _embedded(a, ref).then((s) {
          embedded.addAll(s);
          check(s);
        }),
        for (var i = 0; i < asked.length; i++)
          client
              .streams(asked[i], ref.type, ref.streamId)
              .then(
                (raw) {
                  answers[i] = [
                    for (final s in raw.take(200)) ?StremioStream.parse(s),
                  ];
                  check(answers[i]!);
                },
                onError: (Object e) {
                  failure ??= e;
                },
              ),
      ]),
      first.future,
      streamGrace,
    );

    final found = <(StremioAddon, StremioStream)>[
      for (final s in embedded) (a, s),
      for (var i = 0; i < asked.length; i++)
        for (final s in answers[i] ?? const <StremioStream>[]) (asked[i], s),
    ];
    final sources = await _sources(found, youtube);
    if (sources.isEmpty) {
      final pages = <String>{};
      return {
        'videoSources': const [],
        'error': _whyNothing(found, asked, failure),
        'externalLinks': [
          for (final (x, s) in found)
            if (s.toExternalLink(x.name) case final link?)
              if (pages.add(link.url)) link,
        ].take(20).toList(),
      };
    }
    _markDefault(sources);
    final picked = sources.firstWhere((s) => s.row['isDefault'] == true);
    final extra = await subtitles.timeout(
      subtitleGrace,
      onTimeout: () => const [],
    );
    final tracks = stremioSubtitles([
      ...picked.stream.subtitles,
      for (final s in sources) ...s.stream.subtitles,
      for (final (_, track) in extra) track,
    ]);
    final private = {
      for (final (a, s) in found)
        if (a.isPrivate)
          for (final t in s.subtitles) t['url'],
      for (final (a, track) in extra)
        if (a.isPrivate) track['url'],
    };
    for (final t in tracks) {
      if (private.contains(t['file'])) onPrivateLink?.call('${t['file']}');
    }
    return {
      'videoUrl': picked.row['videoUrl'],
      'type': picked.row['type'],
      'headers': picked.row['headers'] ?? const <String, String>{},
      'live': _isLive(
        ref,
        _previews[StremioRef(ref.type, ref.metaId).encode()],
      ),
      'videoSources': [for (final s in sources) s.row],
      'subtitles': tracks,
    };
  }

  bool _canPlay(StremioStream s) => switch (s.kind) {
    StremioStreamKind.direct => s.container != 'mkv' || playsMatroska(),
    StremioStreamKind.youtube => true,
    StremioStreamKind.torrent => torrents(),
    StremioStreamKind.external => false,
  };

  /// The streams an addon ships inside the title's page.
  Future<List<StremioStream>> _embedded(StremioAddon a, StremioRef ref) async {
    if (a.id == StremioDefaults.cinemetaId ||
        !a.manifest.accepts('meta', ref.type, ref.metaId)) {
      return const [];
    }
    try {
      final meta = await client.meta(a, ref.type, ref.metaId);
      return [
        for (final v in jsonMaps(meta?['videos']))
          if (jsonText(v['id']) == ref.streamId)
            for (final s in jsonMaps(v['streams'])) ?StremioStream.parse(s),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _fromYoutube(String id) async {
    try {
      return await _youtube(id).timeout(const Duration(seconds: 15));
    } catch (_) {
      return null;
    }
  }

  Future<List<_Source>> _sources(
    List<(StremioAddon, StremioStream)> found,
    Map<String, Future<String?>> youtube,
  ) async {
    final seen = <String>{};
    final counts = <String, int>{};
    final direct = <_Source>[];
    final torrent = <_Source>[];
    for (final (a, s) in found) {
      if (!_canPlay(s)) continue;
      final url = switch (s.kind) {
        StremioStreamKind.youtube => await youtube[s.target],
        StremioStreamKind.torrent => s.magnet,
        _ => s.target,
      };
      if (url == null || !seen.add(url)) continue;
      final n = counts[a.id] = (counts[a.id] ?? 0) + 1;
      if (n > _maxStreamsPerAddon) continue;
      if (a.isPrivate) onPrivateLink?.call(url);
      final isTorrent = s.kind == StremioStreamKind.torrent;
      (isTorrent ? torrent : direct).add((
        stream: s,
        row: s.toSource(
          a.name,
          url: url,
          type: switch (s.kind) {
            StremioStreamKind.youtube => 'mp4',
            StremioStreamKind.direct => s.container,
            _ => null,
          },
        ),
      ));
    }
    return [...direct, ...torrent];
  }

  /// The addon's order is the person's own setting, so its first stream wins
  /// unless it is one this device is likely to choke on.
  void _markDefault(List<_Source> sources) {
    bool safe(_Source s) {
      final warnings = s.row['warnings'] as List;
      if (warnings.contains('dolby-vision') ||
          warnings.contains('atmos-audio')) {
        return false;
      }
      return playsMatroska() ||
          s.stream.container != null ||
          !s.stream.notWebReady;
    }

    final pick = sources.where(safe).firstOrNull ?? sources.first;
    pick.row['isDefault'] = true;
  }

  String _whyNothing(
    List<(StremioAddon, StremioStream)> found,
    List<StremioAddon> asked,
    Object? failure,
  ) {
    bool any(StremioStreamKind kind) => found.any((f) => f.$2.kind == kind);
    if (any(StremioStreamKind.direct)) return _label('stremio.error_only_mkv');
    if (any(StremioStreamKind.external)) return _label('stremio.only_external');
    if (any(StremioStreamKind.torrent)) {
      return _label('stremio.error_only_torrents');
    }
    if (any(StremioStreamKind.youtube)) return _label('stremio.error_youtube');
    if (asked.isEmpty) return _label('stremio.error_no_stream_addon');
    return failure == null
        ? _label('stremio.error_no_streams')
        : describe(failure);
  }

  Future<List<(StremioAddon, Map<String, dynamic>)>> _subtitles(
    StremioRef ref,
  ) async {
    Future<List<(StremioAddon, Map<String, dynamic>)>> ask(
      StremioAddon a,
    ) async {
      try {
        return [
          for (final t in await client.subtitles(a, ref.type, ref.streamId))
            (a, t),
        ];
      } catch (_) {
        return const [];
      }
    }

    final lists = await Future.wait([
      for (final x in _enabled)
        if (x.manifest.accepts('subtitles', ref.type, ref.streamId)) ask(x),
    ]);
    return [for (final l in lists) ...l];
  }

  /// Whether the addon itself, not another one, has something to play for a
  /// title. An addon that borrows Cinemeta's list "finds" every title there
  /// is, so a match by name says nothing about it.
  Future<bool> hasStreams(
    String id,
    String contentUrl, {
    int? season,
    int? episode,
  }) async {
    final a = _addon(id);
    final ref = StremioRef.parse(contentUrl);
    if (a == null || ref == null) return false;
    var videoId = ref.streamId;
    if (ref.videoId == null && ref.type != 'movie' && ref.type != 'tv') {
      final page = await load(id, contentUrl);
      final episodes = jsonMaps(page['episodes']);
      final wanted =
          episodes
              .where((e) => e['season'] == season && e['episode'] == episode)
              .firstOrNull ??
          episodes.where((e) => e['season'] != 0).firstOrNull ??
          episodes.firstOrNull;
      final parsed = StremioRef.parse('${wanted?['mediaRef'] ?? ''}');
      if (parsed == null) return false;
      videoId = parsed.streamId;
    }
    Future<bool> plays(Iterable<StremioStream> streams) async =>
        streams.any(
          (s) => s.kind != StremioStreamKind.youtube && _canPlay(s),
        ) ||
        switch (streams
            .where((s) => s.kind == StremioStreamKind.youtube)
            .firstOrNull) {
          final s? => await _fromYoutube(s.target) != null,
          null => false,
        };
    if (_youtubeVideo.firstMatch(videoId)?.group(1) case final id?) {
      return await _fromYoutube(id) != null;
    }
    try {
      final target = StremioRef(ref.type, ref.metaId, videoId);
      if (await plays(await _embedded(a, target))) return true;
      if (!a.manifest.accepts('stream', ref.type, videoId)) return false;
      final raw = await client.streams(a, ref.type, videoId);
      return await plays([for (final s in raw) ?StremioStream.parse(s)]);
    } catch (_) {
      return false;
    }
  }
}

typedef _Source = ({StremioStream stream, Map<String, dynamic> row});

class _Cursor {
  final List<int> _counts = [];
  String? _firstId;

  int skipFor(int page) {
    var skip = 0;
    for (var i = 0; i < page - 1; i++) {
      skip += i < _counts.length
          ? _counts[i]
          : _counts.isEmpty
          ? 100
          : _counts.first;
    }
    return skip;
  }

  /// False when the addon ignored `skip` and sent its first page again.
  bool record(int page, List<Map<String, dynamic>> metas) {
    final id = metas.isEmpty ? null : jsonText(metas.first['id']);
    if (page == 1) {
      _firstId = id;
      _counts
        ..clear()
        ..add(metas.length);
      return true;
    }
    if (page == _counts.length + 1) _counts.add(metas.length);
    return id != null && id != _firstId;
  }
}
