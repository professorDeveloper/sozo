import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/core/content/rating_text.dart';

String movieTitle(MovieEntity movie) {
  final title = movie.title.trim();
  if (title.isNotEmpty) return title;
  final slugTitle = cleanLabel(movie.slug);
  if (slugTitle.isNotEmpty) return slugTitle;
  final externalTitle = cleanLabel(movie.externalId);
  if (externalTitle.isNotEmpty) return externalTitle;
  final provider = movie.provider.trim();
  return provider.isNotEmpty ? provider : 'home.untitled'.tr();
}

String movieDescription(MovieEntity movie) {
  // rating/year are nullable — interpolating them directly rendered the literal
  // "null/10null" in the banner subtitle. Guard and separate them.
  final stats = <String>[
    ?ratingOutOfTen(movie.rating),
    if (movie.year != null) '${movie.year}',
  ].join(' · ');
  final desc = movie.description.trim();
  return [if (stats.isNotEmpty) stats, if (desc.isNotEmpty) desc].join('  ');
}

List<String> movieMetaLabels(MovieEntity movie) {
  final quality = primaryQuality(movie);
  return _distinctLabels([
    if (movie.year != null) movie.year.toString(),
    ?ratingOutOfTen(movie.rating),
    ?quality,
    if (movie.category.trim().isNotEmpty) cleanLabel(movie.category),
  ]);
}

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
