/// The rows of the Archive's home page, which double as its genres.
enum ArchiveShelf {
  mostWatched(
    'popular',
    'archive.most_watched',
    'collection:feature_films',
    genre: false,
  ),
  comedy('comedy', 'home.comedy', 'collection:Comedy_Films'),
  silent('silent', 'archive.silent', 'collection:silent_films'),
  sciFiHorror(
    'scifi-horror',
    'archive.scifi_horror',
    'collection:(SciFi_Horror OR film_scifi)',
  ),
  noir('noir', 'archive.noir', 'collection:Film_Noir'),
  mystery(
    'mystery',
    'onboarding.genre_names.mystery',
    'collection:feature_films AND subject:(mystery OR detective)',
  ),
  western(
    'western',
    'onboarding.genre_names.western',
    'collection:feature_films AND subject:western',
  ),
  cartoons(
    'cartoons',
    'archive.cartoons',
    'collection:(classic_cartoons OR vintage_cartoons)',
  ),
  everyday('everyday', 'archive.everyday', 'collection:prelinger'),
  newsreels('newsreels', 'archive.newsreels', 'collection:universal_newsreels'),
  firstFilms(
    'first-films',
    'archive.first_films',
    'collection:(georgesmelies OR segundodechomon)',
  ),
  // Asked this way round because an upload may name no year at all.
  openFilms(
    'open-films',
    'archive.open_films',
    'mediatype:movies AND NOT year:[1800 TO 1999]',
  ),
  adventure(
    'adventure',
    'onboarding.genre_names.adventure',
    'collection:feature_films AND subject:adventure',
    home: false,
  ),
  drama(
    'drama',
    'onboarding.genre_names.drama',
    'collection:feature_films AND subject:drama',
    home: false,
  ),
  romance(
    'romance',
    'onboarding.genre_names.romance',
    'collection:feature_films AND subject:romance',
    home: false,
  ),
  war(
    'war',
    'onboarding.genre_names.war',
    'collection:feature_films AND subject:war',
    home: false,
  ),
  music(
    'music',
    'onboarding.genre_names.music',
    'collection:feature_films AND subject:(musical OR music)',
    home: false,
  );

  const ArchiveShelf(
    this.slug,
    this.labelKey,
    this.query, {
    this.home = true,
    this.genre = true,
  });

  /// Part of saved links and home-screen settings, so it does not change.
  final String slug;
  final String labelKey;

  /// Always asked together with the rights rule.
  final String query;

  final bool home;
  final bool genre;

  static ArchiveShelf? fromSlug(String slug) =>
      values.where((s) => s.slug == slug).firstOrNull;
}
