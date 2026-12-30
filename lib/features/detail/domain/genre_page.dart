import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';

/// What a genre on a title opens. With [catalogueId], the genre as that
/// catalogue lists it, since its record is where the word comes from;
/// otherwise the genre on the title's own [provider].
ViewAllEntity? genrePage(
  String genre, {
  required String provider,
  String? catalogueId,
}) {
  final slug = genreSlug(genre);
  if (slug.isEmpty) return null;
  final kind = catalogueId == null ? null : Catalogue.fromId(catalogueId)?.kind;
  return kind == null
      ? ViewAllEntity(
          type: 'genre',
          slug: slug,
          name: genre.trim(),
          provider: provider,
        )
      : ViewAllEntity(
          type: 'catalogue-genre',
          slug: '$kind:$slug',
          name: genre.trim(),
        );
}

/// "Action & Adventure" is action-adventure. An apostrophe stays: Uzbek sites
/// file under the word as it is spelled.
String genreSlug(String genre) => genre
    .toLowerCase()
    .replaceAll(_between, '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

final RegExp _between = RegExp(r"[^\p{L}\p{M}\p{N}'’‘ʻʼ`]+", unicode: true);
