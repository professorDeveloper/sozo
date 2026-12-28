import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/services/episode_title.dart';

void main() {
  void check(String raw, String title, int? episode) => test(raw, () {
    final split = splitEpisodeTitle(raw);
    expect((split.title, split.episode), (title, episode));
  });

  check('Tank Chair Episode 12 [END]', 'Tank Chair', 12);
  check('Naruto - Ep. 5', 'Naruto', 5);
  check('Наруто 5 серия', 'Наруто', 5);
  check('Naruto 12-qism', 'Naruto', 12);
  check('Star Wars: Episode IV', 'Star Wars: Episode IV', null);
  check('Naruto Episode 1-220', 'Naruto Episode 1-220', null);
  check('Blade Runner 2049', 'Blade Runner 2049', null);
  check('Episode 5', 'Episode 5', null);
}
