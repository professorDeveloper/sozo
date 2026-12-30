import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/genre_page.dart';

void main() {
  test('a genre as an address', () {
    expect(genreSlug('Science Fiction'), 'science-fiction');
    expect(genreSlug('Action & Adventure'), 'action-adventure');
    expect(genreSlug('Sci-Fi & Fantasy'), 'sci-fi-fantasy');
    expect(genreSlug(' Slice of Life. '), 'slice-of-life');
    expect(genreSlug('Боевик / Драма'), 'боевик-драма');
    expect(genreSlug("Qo'rqinchli"), "qo'rqinchli");
    expect(genreSlug('हास्य'), 'हास्य');
    expect(genreSlug('&'), isEmpty);
  });

  test('opens on the source the title is from, under its own name', () {
    final page = genrePage('Action & Adventure', provider: 'vidapi')!;
    expect(
      (page.type, page.slug, page.name, page.provider),
      ('genre', 'action-adventure', 'Action & Adventure', 'vidapi'),
    );
    expect(genrePage('...', provider: 'vidapi'), isNull);
  });

  test('a catalogue record opens the genre in that catalogue', () {
    final page = genrePage(
      'Slice of Life',
      provider: 'src',
      catalogueId: 'cat:anilist-manga',
    )!;
    expect(
      (page.type, page.slug, page.provider),
      ('catalogue-genre', 'anilist-manga:slice-of-life', null),
    );
  });

  test('a record under a source nobody knows as a catalogue', () {
    final page = genrePage('Drama', provider: 'src', catalogueId: 'src')!;
    expect((page.type, page.provider), ('genre', 'src'));
  });
}
