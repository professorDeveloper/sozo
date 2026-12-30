import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/home/presentation/section_label_text.dart';

// Without a loaded language a translated name reads as its key.
void main() {
  test('the names sources share are translated', () {
    const names = {
      'Popular Movies': 'home_rails.popular_movies',
      'POPULAR FILM': 'home_rails.popular_movies',
      'TV Series Popular': 'home_rails.popular_series',
      'Popular TV': 'home_rails.popular_series',
      'Top Rated Movies': 'home_rails.top_movies',
      'Trending TV Shows': 'home_rails.trending_series',
      'Latest Movies': 'home_rails.latest_movies',
      'Now Playing': 'home_rails.now_playing',
      'Top-rated': 'search.discovery.highest',
      ' trending ': 'home.trending',
    };
    names.forEach((name, key) => expect(sectionLabelText(name), key));
  });

  test('a name of the source\'s own is left as it came', () {
    for (final name in [
      'Top K-Drama',
      'Series recientes',
      'Аниме',
      '',
      'Top',
    ]) {
      expect(sectionLabelText(name), name);
    }
  });
}
