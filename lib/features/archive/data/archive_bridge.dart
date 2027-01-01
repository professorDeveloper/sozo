import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:soplay/core/player/media_controller.dart'
    show nativeLanguageName;
import 'package:soplay/features/archive/data/archive_client.dart';
import 'package:soplay/features/archive/data/archive_poster_store.dart';
import 'package:soplay/features/archive/domain/archive_files.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';
import 'package:soplay/features/archive/domain/archive_posters.dart';
import 'package:soplay/features/archive/domain/archive_rights.dart';
import 'package:soplay/features/archive/domain/archive_shelves.dart';
import 'package:soplay/features/archive/domain/archive_text.dart';

/// Films that are free to watch by law, from the Internet Archive.
///
/// Speaks the JSON shapes the on-device hosts emit, so `ia:` rides the same
/// repository branches as `jf:` and `st:`. Which films it shows is decided by
/// [ArchiveRights] and nowhere else.
class ArchiveBridge {
  ArchiveBridge({
    ArchiveClient? client,
    String Function(String key)? label,
    DateTime Function()? now,
    Future<void> Function()? placePosters,
  }) : _client = client ?? ArchiveClient(),
       _placePosters =
           placePosters ?? (() => ArchivePosterStore.place(imageUrl)),
       _label = label ?? ((k) => k.tr()),
       _now = now ?? DateTime.now,
       _rights = ArchiveRights(now: now);

  static const String prefix = 'ia:';
  static const String providerId = 'ia:archive';
  static const String name = 'Internet Archive';
  static const String icon = 'assets/icons/film_archive.svg';
  static const String site = 'https://archive.org';

  static const int pageSize = 40;
  static const int _shelfSize = 20;
  static const int _bannerSize = 6;
  static const int _atOnce = 4;

  final ArchiveClient _client;
  final String Function(String key) _label;
  final DateTime Function() _now;
  final ArchiveRights _rights;
  final Future<void> Function() _placePosters;

  Map<String, dynamic> provider() => {
    'id': providerId,
    'name': name,
    'icon': icon,
    'baseUrl': site,
    'description': _label('archive.description'),
  };

  String describe(Object error) {
    if (error is _NotShown) return _label(error.labelKey);
    if (error is! ArchiveException) return error.toString();
    return _label(switch (error.kind) {
      ArchiveErrorKind.unreachable => 'archive.error_unreachable',
      ArchiveErrorKind.timeout => 'archive.error_slow',
      ArchiveErrorKind.busy => 'archive.error_busy',
      ArchiveErrorKind.server => 'archive.error_server',
      ArchiveErrorKind.notFound => 'archive.error_not_found',
    });
  }

  // --- lists ---------------------------------------------------------------

  static String detailUrl(String identifier) => '$site/details/$identifier';

  static String imageUrl(String identifier) => '$site/services/img/$identifier';

  static String fileUrl(String identifier, String name) => Uri(
    scheme: 'https',
    host: 'archive.org',
    pathSegments: ['download', identifier, ...name.split('/')],
  ).toString();

  /// Whether [url] is a film of this source: too slow over the one connection
  /// a player opens, and moved to another server by a redirect every time.
  static bool isFilm(String provider, String url) {
    final uri = Uri.tryParse(url);
    return provider == providerId &&
        uri != null &&
        uri.host == 'archive.org' &&
        uri.path.startsWith('/download/');
  }

  static Map<String, dynamic> _card(ArchiveItem item) => {
    'provider': providerId,
    'externalId': item.identifier,
    'title': item.title,
    'description': '',
    'slug': item.identifier,
    'contentUrl': detailUrl(item.identifier),
    'thumbnail': imageUrl(item.identifier),
    'banner': imageUrl(item.identifier),
    'year': item.year,
    'type': 'Movie',
  };

  static final RegExp _forIpod = RegExp(r'\bipod\b', caseSensitive: false);

  /// The same film is often there several times; the most watched copy stays.
  List<Map<String, dynamic>> _cards(Iterable<ArchiveItem> items) {
    final seen = <String>{};
    return [
      for (final item in items)
        if (_rights.allows(item, listed: true) &&
            !_forIpod.hasMatch(item.rawTitle) &&
            seen.add('${ArchiveText.key(item.title)}|${item.year}'))
          _card(item),
    ];
  }

  Future<ArchivePage> _shelf(ArchiveShelf shelf, {int page = 1}) =>
      _client.search(_rights.query(shelf.query), page: page, rows: pageSize);

  Future<Map<String, dynamic>> getMainPage() async {
    final posters = _placePosters();
    final shelves = ArchiveShelf.values.where((s) => s.home).toList();
    final found = <ArchiveShelf, List<Map<String, dynamic>>>{};
    Object? failure;
    var next = 0;

    Future<void> worker() async {
      while (next < shelves.length) {
        final shelf = shelves[next++];
        try {
          found[shelf] = _cards((await _shelf(shelf)).items);
        } catch (e) {
          failure ??= e;
          // No use asking for the other rows of a site that is not answering.
          if (e is! ArchiveException || e.isOutage) next = shelves.length;
        }
      }
    }

    await Future.wait([for (var i = 0; i < _atOnce; i++) worker()]);
    final sections = [
      for (final s in shelves)
        if (found[s] case final cards? when cards.isNotEmpty)
          {
            'key': 'ia-${s.slug}',
            'label': _label(s.labelKey),
            'viewAll': {'type': 'ia', 'slug': s.slug},
            'items': cards.take(_shelfSize).toList(),
          },
    ];
    await posters;
    return {
      'provider': providerId,
      'banner': _banner(_bannerFilms(found)),
      'sections': sections,
      if (sections.isEmpty)
        'error': describe(
          failure ?? const ArchiveException(ArchiveErrorKind.server),
        ),
    };
  }

  /// One row instead of all of them, to see whether the Archive answers.
  Future<Map<String, dynamic>> probe() async {
    final page = await getSection(ArchiveShelf.mostWatched.slug);
    return {
      'provider': providerId,
      'banner': const [],
      'sections': [
        {
          'key': 'ia-${ArchiveShelf.mostWatched.slug}',
          'label': _label(ArchiveShelf.mostWatched.labelKey),
          'viewAll': {'type': 'ia', 'slug': ArchiveShelf.mostWatched.slug},
          'items': page['items'],
        },
      ],
    };
  }

  /// The films with a poster to fill the screen with. The Archive's own frames
  /// stand in only when there are too few.
  List<Map<String, dynamic>> _bannerFilms(
    Map<ArchiveShelf, List<Map<String, dynamic>>> found,
  ) {
    final seen = <Object?>{};
    final films = [
      for (final shelf in ArchiveShelf.values)
        for (final card in found[shelf] ?? const <Map<String, dynamic>>[])
          if (ArchivePosters.has(card['externalId'] as String?) &&
              seen.add(card['externalId']))
            card,
    ];
    return films.length < _bannerSize
        ? found[ArchiveShelf.mostWatched] ?? const []
        : films;
  }

  /// A different handful of the best-known films each day.
  List<Map<String, dynamic>> _banner(List<Map<String, dynamic>> cards) {
    if (cards.length <= _bannerSize) return cards;
    final now = _now();
    final day = DateTime.utc(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime.utc(2000)).inDays;
    final start = day * _bannerSize % cards.length;
    return [
      for (var i = 0; i < _bannerSize; i++) cards[(start + i) % cards.length],
    ];
  }

  Map<String, dynamic> _paged(ArchivePage found, int page) => {
    'provider': providerId,
    'items': _cards(found.items),
    'page': page,
    'totalPages': math.max(1, (found.total / pageSize).ceil()),
  };

  /// A "see all" page or, as `genre:<slug>`, a genre.
  Future<Map<String, dynamic>> getSection(String slug, {int page = 1}) async {
    final shelf = ArchiveShelf.fromSlug(
      slug.startsWith('genre:') ? slug.substring(6) : slug,
    );
    if (shelf == null) throw const _NotShown('archive.error_not_found');
    return _paged(await _shelf(shelf, page: page), page);
  }

  static final RegExp _edges = RegExp(
    r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
    unicode: true,
  );
  static final RegExp _wordOnly = RegExp(
    r'^[\p{L}\p{M}\p{N}]+$',
    unicode: true,
  );

  static final RegExp _aYear = RegExp(r'^(?:1[89]|20)\d\d$');

  /// What was typed, in the Archive's query language. A word may be in the
  /// title, in the makers or in the subjects, and the next one elsewhere:
  /// "keaton general", "nosferatu 1922". Each matches from its start, so
  /// "gullivers" finds "Gulliver's"; one with a mark inside it is quoted, which
  /// leaves nothing the search could read as an instruction.
  @visibleForTesting
  static String searchQuery(String text) {
    final typed = text.toLowerCase().replaceAll(RegExp('[’`‘]'), "'");
    return [
      for (final raw in typed.split(RegExp(r'\s+')).take(8))
        if (raw.replaceAll(_edges, '') case final word when word.isNotEmpty)
          if (_term(word) case final term)
            '(title:$term OR creator:$term OR subject:$term'
                '${_aYear.hasMatch(word) ? ' OR year:$word' : ''})',
    ].join(' AND ');
  }

  static String _term(String word) {
    if (!_wordOnly.hasMatch(word)) {
      return '"${word.replaceAll(RegExp(r'["\\]'), ' ')}"';
    }
    if (word.length < 3) return '"$word"';
    final plural = word.length > 4 && word.endsWith('s');
    return '${plural ? word.substring(0, word.length - 1) : word}*';
  }

  Future<Map<String, dynamic>> search(String text, {int page = 1}) async {
    final wanted = searchQuery(text);
    try {
      if (wanted.isEmpty) return _paged((items: const [], total: 0), page);
      final found = await _client.search(
        _rights.query(wanted),
        page: page,
        rows: pageSize,
      );
      return {..._paged(found, page), 'query': text};
    } catch (e) {
      return {
        'provider': providerId,
        'items': const [],
        'query': text,
        'page': page,
        'totalPages': page,
        'error': describe(e),
      };
    }
  }

  List<Map<String, dynamic>> genres() => [
    for (final s in ArchiveShelf.values)
      if (s.genre)
        {
          'provider': providerId,
          'slug': s.slug,
          'name': _label(s.labelKey),
          'url': '',
          'image': '',
        },
  ];

  // --- one title -----------------------------------------------------------

  Future<ArchiveRecord> _open(String address) async {
    final identifier = ArchiveItem.identifierOf(address);
    if (identifier == null) throw const _NotShown('archive.error_not_found');
    final record = await _client.item(identifier);
    if (!_rights.allows(record.item)) {
      throw const _NotShown('archive.error_not_offered');
    }
    return record;
  }

  Future<Map<String, dynamic>> load(String contentUrl) async {
    try {
      return _detail(await _open(contentUrl));
    } catch (e) {
      return {
        'provider': providerId,
        'contentUrl': contentUrl,
        'episodes': const [],
        'error': describe(e),
      };
    }
  }

  Map<String, dynamic> _detail(ArchiveRecord record) {
    final item = record.item;
    final parts = ArchiveFiles.parts(record.files);
    if (parts.isEmpty) throw const _NotShown('archive.error_no_file');
    final serial = parts.length > 1;
    final names = serial
        ? ArchiveFiles.names(parts, item: item.title)
        : const <String?>[];
    final whole = serial ? null : parts.single.length ?? item.runtime;
    final poster = _poster(record);
    return {
      'provider': providerId,
      'contentId': item.identifier,
      'contentUrl': detailUrl(item.identifier),
      'title': item.title,
      'description': item.description,
      'thumbnail': poster,
      'banner': poster,
      'year': item.year,
      'duration': ?_runtime(whole),
      'country': ?item.text('country'),
      'director': ?item.maker,
      'genres': item.genres,
      'type': serial ? 'Series' : 'Movie',
      'isSerial': serial,
      'cast': const [],
      'related': const [],
      'episodes': [
        for (final (i, part) in parts.indexed)
          {
            'episode': i + 1,
            'label': serial
                ? names[i] ?? '${_label('archive.part')} ${i + 1}'
                : item.title,
            'mediaRef': serial
                ? '${item.identifier}/${part.key}'
                : item.identifier,
            'runtime': ?_runtime(serial ? part.length : whole),
          },
      ],
    };
  }

  static final RegExp _posterName = RegExp(
    r'(?:poster|cover).*\.(?:jpe?g|png)$',
    caseSensitive: false,
  );

  /// The Archive keeps small frames of its films. A few uploads bring a poster.
  static String _poster(ArchiveRecord record) {
    final id = record.item.identifier;
    for (final f in record.files) {
      if (_posterName.hasMatch(f.name) &&
          f.size > 20000 &&
          f.size < 3000000 &&
          !f.name.contains('.thumbs/')) {
        return fileUrl(id, f.name);
      }
    }
    return imageUrl(id);
  }

  static String? _runtime(Duration? length) {
    final minutes = length?.inMinutes ?? 0;
    if (minutes <= 0) return null;
    if (minutes < 60) return '$minutes min';
    final rest = minutes % 60;
    return rest == 0 ? '${minutes ~/ 60}h' : '${minutes ~/ 60}h ${rest}m';
  }

  // --- playback ------------------------------------------------------------

  Future<Map<String, dynamic>> loadLinks(String mediaRef) async {
    try {
      final slash = mediaRef.startsWith('http') ? -1 : mediaRef.indexOf('/');
      final record = await _open(
        slash < 0 ? mediaRef : mediaRef.substring(0, slash),
      );
      final parts = ArchiveFiles.parts(record.files);
      final part = slash < 0
          ? parts.firstOrNull
          : parts
                .where((p) => p.key == mediaRef.substring(slash + 1))
                .firstOrNull;
      if (part == null) throw const _NotShown('archive.error_no_file');
      return _links(record, part, only: parts.length == 1);
    } catch (e) {
      return {'videoSources': const [], 'error': describe(e)};
    }
  }

  Map<String, dynamic> _links(
    ArchiveRecord record,
    ArchivePart part, {
    required bool only,
  }) {
    final item = record.item;
    final preferred = part.preferred;
    // On a silent film a machine only hears the piano.
    final silent =
        item.collections.contains('silent_films') ||
        item.subjects.any((s) => s.toLowerCase().contains('silent'));
    return {
      'videoUrl': fileUrl(item.identifier, preferred.name),
      'type': 'mp4',
      'headers': const <String, String>{},
      'videoSources': [
        for (final f in part.qualities)
          {
            'quality': f.lines > 0 ? '${f.lines}p' : 'MP4',
            'videoUrl': fileUrl(item.identifier, f.name),
            'type': 'mp4',
            if (f.lines > 0) 'height': f.lines,
            'sizeBytes': f.size,
            'isDefault': identical(f, preferred),
            'accessible': true,
          },
      ],
      'subtitles': [
        for (final s in ArchiveFiles.subtitles(record.files, part, only: only))
          if (!s.automatic || !silent)
            {
              'label': s.automatic
                  ? _label('archive.auto_subtitles')
                  : nativeLanguageName(s.language) ??
                        ArchiveText.title(s.file.stem),
              'file': fileUrl(item.identifier, s.file.name),
              'default': false,
            },
      ],
    };
  }

  @visibleForTesting
  ArchiveRights get rights => _rights;
}

/// A title the app will not show or cannot play, by the words that say why.
class _NotShown implements Exception {
  const _NotShown(this.labelKey);

  final String labelKey;
}
