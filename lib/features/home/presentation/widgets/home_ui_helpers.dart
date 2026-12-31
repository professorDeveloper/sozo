import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/core/content/rating_text.dart';

String movieTitle(MovieEntity movie) {
  final title = movie.title.trim();
  if (title.isNotEmpty) return title;
  final slugTitle = cleanLabel(movie.slug);
  if (slugTitle.isNotEmpty) return slugTitle;
  final externalTitle = cleanLabel(movie.externalId);
  if (externalTitle.isNotEmpty) return externalTitle;
  final source = sourceName(movie.provider);
  return source.isNotEmpty ? source : 'home.untitled'.tr();
}

/// Without the year and score: [movieMetaLabels] has them, on the same banner.
String movieDescription(MovieEntity movie) => movie.description.trim();

List<String> movieMetaLabels(MovieEntity movie) {
  final quality = primaryQuality(movie);
  return _distinctLabels([
    if (movie.year != null) movie.year.toString(),
    ?ratingOutOfTen(movie.rating),
    ?quality,
    if (movie.category.trim().isNotEmpty) _categoryText(movie.category),
  ]);
}

String _categoryText(String category) =>
    switch (category.trim().toLowerCase()) {
      'movie' || 'movies' || 'film' => 'trakt.movie'.tr(),
      'tv' || 'series' || 'show' || 'tv series' => 'detail.format_tv'.tr(),
      'anime' => 'ext.type_anime'.tr(),
      _ => cleanLabel(category),
    };

String? primaryQuality(MovieEntity movie) {
  final qualities = movie.qualities;
  if (qualities == null || qualities.isEmpty) return null;
  final quality = qualities.first.trim();
  return quality.isEmpty ? null : quality;
}

List<String> _distinctLabels(List<String> labels) {
  final seen = <String>{};
  final result = <String>[];
  for (final label in labels) {
    final cleaned = label.trim();
    if (cleaned.isEmpty) continue;
    if (seen.add(cleaned.toLowerCase())) result.add(cleaned);
  }
  return result;
}

String cleanLabel(String value) {
  final source = value.trim().replaceAll(RegExp(r'[-_]+'), ' ');
  if (source.isEmpty) return '';
  return source
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map(
        (w) => w.length == 1
            ? w.toUpperCase()
            : '${w[0].toUpperCase()}${w.substring(1)}',
      )
      .join(' ');
}
