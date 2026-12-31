import 'package:easy_localization/easy_localization.dart';

/// A rail's name in the viewer's language.
///
/// Sources name their rails in English, mostly with the same few phrases.
/// Those are translated; a name of a source's own is shown as it came.
String sectionLabelText(String label) {
  final words = label
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();
  final key = _whole[words] ?? _composed(words);
  return key == null ? label : key.tr();
}

String? _composed(String words) {
  for (final MapEntry(key: phrase, value: kind) in _kinds.entries) {
    final rest = words.startsWith('$phrase ')
        ? words.substring(phrase.length + 1)
        : words.endsWith(' $phrase')
        ? words.substring(0, words.length - phrase.length - 1)
        : null;
    final what = _things[rest];
    if (what != null) return 'home_rails.${kind}_$what';
  }
  return null;
}

/// The longer phrase first: "top rated movies" is not "top" and "rated movies".
const _kinds = {
  'top rated': 'top',
  'highest rated': 'top',
  'most popular': 'popular',
  'trending now': 'trending',
  'recently added': 'latest',
  'recently updated': 'latest',
  'popular': 'popular',
  'trending': 'trending',
  'top': 'top',
  'latest': 'latest',
  'new': 'latest',
  'recent': 'latest',
};

const _things = {
  'movies': 'movies',
  'movie': 'movies',
  'films': 'movies',
  'film': 'movies',
  'tv': 'series',
  'tv shows': 'series',
  'tv series': 'series',
  'shows': 'series',
  'series': 'series',
};

const _whole = {
  'popular': 'home.popular',
  'most popular': 'home.popular',
  'most viewed': 'home.popular',
  'trending': 'home.trending',
  'trending now': 'home.trending',
  'top rated': 'search.discovery.highest',
  'latest': 'home.new_releases',
  'new': 'home.new_releases',
  'newest': 'home.new_releases',
  'new releases': 'home.new_releases',
  'recently added': 'home.new_releases',
  'recently released': 'home.new_releases',
  'latest episodes': 'home_rails.new_releases',
  'new episodes': 'home_rails.new_releases',
  'upcoming': 'search.discovery.upcoming',
  'upcoming movies': 'search.discovery.upcoming',
  'now playing': 'home_rails.now_playing',
  'now playing movies': 'home_rails.now_playing',
  'in theaters': 'home_rails.now_playing',
  'airing today': 'home_rails.airing_today',
  'on the air': 'home_rails.on_the_air',
  'movies': 'search.movies',
  'films': 'search.movies',
  'tv shows': 'search.series',
  'tv series': 'search.series',
  'series': 'search.series',
};
