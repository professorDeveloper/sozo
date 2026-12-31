import 'package:soplay/core/deeplink/deeplink_links.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';

const Set<String> _publicHosts = {
  'www.themoviedb.org',
  'anilist.co',
  'archive.org',
};

/// What sharing a title sends. The store build gives the title's own public
/// page, or nothing when it has none: a home server's address is nobody
/// else's business.
String? titleShareLink({
  required String contentUrl,
  String? provider,
  Edition edition = Edition.app,
}) {
  if (edition.full) {
    return buildShareLink(contentUrl: contentUrl, provider: provider);
  }
  final uri = Uri.tryParse(contentUrl);
  return uri != null && uri.isScheme('https') && _publicHosts.contains(uri.host)
      ? contentUrl
      : null;
}

/// TMDB's page of the services that stream, rent or sell the title in
/// [country]; AniList's page of the title for one TMDB is not known for.
Uri? whereToWatch(DetailEntity detail, {required String country}) {
  final record = detail.record;
  final id = detail.tmdbId ?? record?.tmdbId;
  final page = Uri.tryParse(detail.contentUrl);
  final path = id != null && !(record?.isManga ?? false)
      ? '/${detail.isSerial ? 'tv' : 'movie'}/$id'
      : page?.host == 'www.themoviedb.org'
      ? page!.path
      : null;
  if (path != null) {
    return Uri.https('www.themoviedb.org', '$path/watch', {
      if (country.length == 2) 'locale': country.toUpperCase(),
    });
  }
  return page?.host == 'anilist.co' ? page : null;
}
