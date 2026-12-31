import 'package:soplay/core/js/js_value.dart';

/// A season as TMDB knows it.
class SeasonInfo {
  const SeasonInfo({
    required this.number,
    this.name,
    this.episodes,
    this.year,
    this.poster,
  });

  final int number;
  final String? name;
  final int? episodes;
  final int? year;
  final String? poster;

  /// `extra.seasons`. Anything that is not a season is left out.
  static List<SeasonInfo> listFrom(Object? extra) {
    final rows = extra is Map ? extra['seasons'] : null;
    if (rows is! List) return const [];
    return [
      for (final row in rows)
        if (row is Map)
          if (jsonInt(row['seasonNumber']) case final int number)
            SeasonInfo(
              number: number,
              name: jsonText(row['name']),
              episodes: jsonInt(row['episodeCount']),
              year: DateTime.tryParse('${row['airDate']}')?.year,
              poster: jsonText(row['poster']),
            ),
    ];
  }
}
