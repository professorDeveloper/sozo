import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';

class RecommendedStremioAddon {
  const RecommendedStremioAddon({
    required this.id,
    required this.name,
    required this.manifestUrl,
    required this.aboutKey,
    this.logo,
  });

  /// The manifest id, to tell whether it is already added.
  final String id;
  final String name;
  final String manifestUrl;
  final String aboutKey;
  final String? logo;
}

abstract final class StremioDefaults {
  static const String icon =
      'https://avatars.githubusercontent.com/u/13152917?s=200&v=4';

  static const String cinemetaId = 'com.linvo.cinemeta';

  /// The film and series directory of the Stremio project. Stands in for an
  /// addon that has streams for IMDb titles but no list of titles of its own.
  static const StremioAddon cinemeta = StremioAddon(
    id: cinemetaId,
    manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
    manifest: StremioManifest(
      id: cinemetaId,
      name: 'Cinemeta',
      types: ['movie', 'series'],
      idPrefixes: ['tt'],
      resources: [StremioResource('catalog'), StremioResource('meta')],
      catalogs: [
        StremioCatalog(type: 'movie', id: 'top', extra: _topExtra),
        StremioCatalog(type: 'series', id: 'top', extra: _topExtra),
        StremioCatalog(type: 'movie', id: 'imdbRating', extra: _ratedExtra),
        StremioCatalog(type: 'series', id: 'imdbRating', extra: _ratedExtra),
      ],
    ),
  );

  static const _topExtra = [
    StremioExtra('genre', options: _genres),
    StremioExtra('search'),
    StremioExtra('skip'),
  ];
  static const _ratedExtra = [
    StremioExtra('genre', options: _genres),
    StremioExtra('skip'),
  ];
  static const _genres = [
    'Action',
    'Adventure',
    'Animation',
    'Biography',
    'Comedy',
    'Crime',
    'Documentary',
    'Drama',
    'Family',
    'Fantasy',
    'History',
    'Horror',
    'Mystery',
    'Romance',
    'Sci-Fi',
    'Sport',
    'Thriller',
    'War',
    'Western',
  ];

  /// Public addons that need no account and no setup. Nothing that serves
  /// torrents or other people's copies; anyone can add those by address.
  static const List<RecommendedStremioAddon> recommended = [
    RecommendedStremioAddon(
      id: cinemetaId,
      name: 'Cinemeta',
      manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
      aboutKey: 'stremio.about_cinemeta',
    ),
    RecommendedStremioAddon(
      id: 'com.linvo.stremiochannels',
      name: 'YouTube',
      manifestUrl: 'https://v3-channels.strem.io/manifest.json',
      aboutKey: 'stremio.about_youtube',
    ),
    RecommendedStremioAddon(
      id: 'nl.leander.motorsport-hub',
      name: 'Motorsport Hub',
      manifestUrl: 'https://stream.prototipo.nl/manifest.json',
      aboutKey: 'stremio.about_motorsport',
      logo: 'https://prototipo.nl/mhub-logo.png',
    ),
    RecommendedStremioAddon(
      id: 'org.stremio.opensubtitlesv3',
      name: 'OpenSubtitles v3',
      manifestUrl: 'https://opensubtitles-v3.strem.io/manifest.json',
      aboutKey: 'stremio.about_opensubtitles',
    ),
  ];
}
