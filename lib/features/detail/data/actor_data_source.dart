import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/core/text/search_fold.dart';
import 'package:soplay/features/home/data/models/view_all_paging_model.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/entities/view_all_paging_entity.dart';

/// A person as TMDB knows them, with everything they appeared in.
@immutable
class ActorProfile {
  const ActorProfile({
    required this.id,
    required this.name,
    this.image,
    this.biography = '',
    this.birthday,
    this.birthplace,
    this.titles = const [],
  });

  final int id;
  final String name;
  final String? image;

  /// In the viewer's language where TMDB has it, in English otherwise.
  final String biography;
  final DateTime? birthday;
  final String? birthplace;
  final List<MovieEntity> titles;
}

/// Who somebody is and what they were in, from the title's own source and from
/// TMDB. TMDB is asked through the backend's read-only proxy.
class ActorDataSource {
  ActorDataSource(this._dio, {this.language = 'en', this.adult = false});

  final Dio _dio;
  final String language;
  final bool adult;

  static const _images = 'https://image.tmdb.org/t/p';

  /// One page of what [provider] itself lists under [name].
  Future<ViewAllPagingEntity> fromSource(
    String provider,
    String name, {
    int page = 1,
  }) async {
    final res = await _dio.get<dynamic>(
      '/contents/actor/${Uri.encodeComponent(name)}',
      queryParameters: {'page': page, 'provider': provider},
    );
    return ViewAllPagingModel.fromJson(jsonMap(res.data) ?? const {});
  }

  Future<ActorProfile> byId(int id) async => _profile(await _person(id));

  /// The person called [name], or null when TMDB has nobody by exactly that
  /// name: a stranger's films are worse than none.
  Future<ActorProfile?> byName(String name) async {
    final wanted = _nameKey(name);
    if (wanted.isEmpty) return null;
    final data = await _get('/tmdb/search/person', {'query': name.trim()});
    final rows = [
      for (final r in jsonMaps(data['results']))
        if (jsonInt(r['id']) != null) r,
    ];
    Map<String, dynamic>? best;
    for (final r in rows) {
      final same =
          _nameKey('${r['name']}') == wanted ||
          _nameKey('${r['original_name']}') == wanted;
      if (same && (best == null || _popularity(r) > _popularity(best))) {
        best = r;
      }
    }
    if (best != null) return byId(jsonInt(best['id'])!);
    if (rows.isEmpty) return null;
    // Spellings in another script are only on the person's own record.
    final first = await _person(jsonInt(rows.first['id'])!);
    final aliases = first['also_known_as'];
    final known =
        aliases is List && aliases.any((a) => _nameKey('$a') == wanted);
    return known ? _profile(first) : null;
  }

  Future<Map<String, dynamic>> _person(int id) => _get('/tmdb/person/$id', {
    'append_to_response': 'combined_credits,translations',
  });

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, dynamic> query,
  ) async {
    final res = await _dio.get<dynamic>(path, queryParameters: query);
    return jsonMap(res.data) ?? const {};
  }

  ActorProfile _profile(Map<String, dynamic> raw) => ActorProfile(
    id: jsonInt(raw['id']) ?? 0,
    name: jsonText(raw['name']) ?? '',
    image: _image(raw['profile_path'], 'w500'),
    biography: _biography(raw),
    birthday: DateTime.tryParse('${raw['birthday']}'),
    birthplace: jsonText(raw['place_of_birth']),
    titles: _titles(raw['combined_credits']),
  );

  String _biography(Map<String, dynamic> raw) {
    final translations = raw['translations'];
    final rows = translations is Map
        ? jsonMaps(translations['translations'])
        : const <Map<String, dynamic>>[];
    for (final r in rows) {
      // Cantonese readers read Traditional Chinese.
      final mine = language == 'yue'
          ? r['iso_639_1'] == 'zh' &&
                const {'HK', 'TW'}.contains(r['iso_3166_1'])
          : r['iso_639_1'] == language;
      final data = r['data'];
      final text = mine && data is Map ? jsonText(data['biography']) : null;
      if (text != null) return text;
    }
    return jsonText(raw['biography']) ?? '';
  }

  /// Best known first. TMDB repeats a title for every credit in it, and a talk
  /// show somebody visited is more popular than anything they played in.
  List<MovieEntity> _titles(Object? credits) {
    final rows = [
      for (final r in jsonMaps(credits is Map ? credits['cast'] : null))
        if (jsonInt(r['id']) != null && (adult || r['adult'] != true)) r,
    ];
    rows.sort((a, b) {
      if (_asSelf(a) != _asSelf(b)) return _asSelf(a) ? 1 : -1;
      return _popularity(b).compareTo(_popularity(a));
    });
    final seen = <String>{};
    return [
      for (final r in rows)
        if (_title(r) case final title? when seen.add(title.url)) title,
    ];
  }

  static MovieEntity? _title(Map<String, dynamic> r) {
    final title = jsonText(r['title'] ?? r['name']);
    if (title == null) return null;
    final id = '${jsonInt(r['id'])}';
    final type = r['media_type'] == 'tv' ? 'tv' : 'movie';
    final date = '${r['release_date'] ?? r['first_air_date'] ?? ''}';
    final original = jsonText(r['original_title'] ?? r['original_name']);
    final vote = jsonDouble(r['vote_average']);
    return MovieEntity(
      externalId: id,
      title: title,
      description: jsonText(r['overview']) ?? '',
      slug: id,
      url: 'https://www.themoviedb.org/$type/$id',
      provider: Catalogue.tmdb.id,
      thumbnail: _image(r['poster_path'] ?? r['backdrop_path'], 'w342'),
      banner: _image(r['backdrop_path'], 'w780'),
      year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
      rating: vote != null && vote > 0 ? vote : null,
      qualities: const [],
      category: type,
      altTitles: [if (original != null && original != title) original],
    );
  }

  static String? _image(Object? path, String size) =>
      path is String && path.isNotEmpty ? '$_images/$size$path' : null;

  static double _popularity(Map<String, dynamic> r) =>
      jsonDouble(r['popularity']) ?? 0;

  static final _self = RegExp(
    r'^(self|himself|herself|themselves)\b',
    caseSensitive: false,
  );

  static bool _asSelf(Map<String, dynamic> r) =>
      _self.hasMatch('${r['character'] ?? ''}'.trim());

  /// The words of a name in no order: AniList and TMDB disagree on whether the
  /// family name comes first.
  static String _nameKey(String name) =>
      (searchFold(name).split(' ')..sort()).join(' ');
}
