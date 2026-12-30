import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/data/models/detail_model.dart';

DetailModel _detail(
  Object? extra, {
  String url = 'https://source.test/film',
  bool isSerial = false,
}) => DetailModel.fromJson({
  'title': 'Film',
  'contentUrl': url,
  'isSerial': isSerial,
  'cast': [
    {'id': '1253360', 'name': 'Pedro Pascal'},
  ],
  'extra': extra,
});

void main() {
  test('a source page keeps the score and the TMDB id it came with', () {
    final d = _detail({'tmdbId': 550, 'voteAverage': 8.4});
    expect(d.tmdbId, 550);
    expect(d.score, 8.4);
    expect(_detail({'tmdbId': '550', 'voteAverage': '8.4'}).tmdbId, 550);
    // A source page has no catalogue record, whatever numbers it carries.
    expect(d.record, isNull);
  });

  test('no votes is no score, and nonsense is nothing at all', () {
    expect(_detail({'voteAverage': 0}).score, isNull);
    for (final extra in [null, 'text', <Object>[], <String, Object>{}]) {
      expect(_detail(extra).score, isNull);
      expect(_detail(extra).tmdbId, isNull);
    }
    expect(_detail({'tmdbId': 'abc', 'voteAverage': {}}).tmdbId, isNull);
  });

  test('a film\'s id is not a series\' id', () {
    Object extra(bool isTv) => {'tmdbId': 550, 'tmdbIsTv': isTv};
    expect(_detail(extra(false), isSerial: true).tmdbId, isNull);
    expect(_detail(extra(true), isSerial: true).tmdbId, 550);
  });

  test('a cast id is TMDB\'s only on TMDB\'s own record', () {
    expect(_detail(null).cast.single.tmdbPersonId, isNull);
    expect(
      _detail(
        null,
        url: 'https://www.themoviedb.org/movie/550',
      ).cast.single.tmdbPersonId,
      1253360,
    );
  });
}
