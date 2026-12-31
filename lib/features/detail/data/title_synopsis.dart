import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:soplay/features/detail/domain/services/record_memo.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';

/// A title's description in the viewer's language, where TMDB has one.
class TitleSynopsis {
  TitleSynopsis(this._dio);

  final Dio _dio;

  /// An empty text is an answer too: nobody has written one.
  final RecordMemo<String> _memo = RecordMemo(
    size: 30,
    keep: const Duration(hours: 1),
  );

  static const Map<String, String> _tmdbCodes = {
    'yue': 'zh-HK',
    'pt': 'pt-BR',
    'ckb': 'ku',
  };

  static String _key(String language, int tmdbId, bool isTv) =>
      '$language|$isTv|$tmdbId';

  String? held(String language, {required int tmdbId, required bool isTv}) =>
      _memo.get(_key(language, tmdbId, isTv));

  /// Empty when there is none, null when TMDB could not be asked.
  Future<String?> load(
    String language, {
    required int tmdbId,
    required bool isTv,
  }) async {
    final kept = held(language, tmdbId: tmdbId, isTv: isTv);
    if (kept != null) return kept;
    try {
      final res = await _dio.get<dynamic>(
        '/tmdb/${isTv ? 'tv' : 'movie'}/$tmdbId',
        queryParameters: {'language': _tmdbCodes[language] ?? language},
      );
      final data = res.data;
      if (data is! Map) return null;
      final text = '${data['overview'] ?? ''}'.trim();
      _memo.put(_key(language, tmdbId, isTv), text);
      return text;
    } on DioException catch (e) {
      debugPrint('[synopsis] ${e.message}');
      return null;
    }
  }

  static final RegExp _ordinal = RegExp(
    r'(\d)(?:st|nd|rd|th)\b',
    caseSensitive: false,
  );

  /// Whether [title] is a later season's own page: TMDB tells of the show.
  static bool isLaterSeason(String title) {
    final season = TraktTracker.seasonIn(
      title.replaceAllMapped(_ordinal, (m) => m[1]!),
    );
    return season != null && season > 1;
  }

  static final RegExp _word = RegExp(r"[a-z']+");

  /// Words English cannot do without and its neighbours do not share.
  /// "Her" is "every" in Turkish and Kurdish.
  static const Set<String> _english = {
    'the', 'and', 'with', 'his', 'their', 'who', 'from', 'when', 'by', //
    'for', 'that', 'she', 'they',
  };

  /// Whether [text] is in English. A source with descriptions in the viewer's
  /// own language has nothing to be translated.
  static bool isEnglish(String text) {
    final words = _word.allMatches(text.toLowerCase()).map((m) => m[0]!);
    var hits = 0;
    var all = 0;
    for (final w in words) {
      all++;
      if (_english.contains(w)) hits++;
    }
    return hits >= 2 && hits * 20 >= all;
  }
}
