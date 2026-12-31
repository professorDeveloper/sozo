import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';

import 'tonight_support.dart';

void main() {
  late TonightWorld world;

  setUp(() async => world = await TonightWorld.open());
  tearDown(TonightWorld.close);

  List<TonightCandidate> pick({List<TonightCandidate> more = const []}) =>
      world.pool.picker().pick([...world.pool.own(), ...more]);
  List<String> titles({List<TonightCandidate> more = const []}) => [
    for (final title in pick(more: more)) title.movie.title,
  ];

  test('an empty device has nothing to offer', () {
    expect(pick(), isEmpty);
  });

  test('says how long a title has been in the list once it is long', () async {
    await world.save('New', daysAgo: 3);
    await world.save('Old', daysAgo: 45);
    final reasons = {
      for (final title in pick())
        title.movie.title: (title.reason as SavedReason).since,
    };
    expect(reasons['New'], isNull);
    expect(reasons['Old'], world.now.subtract(const Duration(days: 45)));
  });

  test('a series stopped in the middle, and not a film just opened', () async {
    await world.watch('Series', episode: 5);
    await world.watch('Half a film', progress: 0.5);
    await world.watch('Opened by mistake', progress: 0.01);
    final picked = {for (final t in pick()) t.movie.title: t};
    expect(picked.keys, unorderedEquals(['Series', 'Half a film']));
    expect(picked['Series']!.kind, TonightKind.series);
    expect(picked['Half a film']!.kind, TonightKind.film);
  });

  test('a finished film is not offered again, wherever it is saved', () async {
    await world.watch('Heat', progress: 0.99);
    await world.save('Heat');
    await world.save('Heat', provider: 'other');
    expect(titles(), isEmpty);
  });

  test('unless it was put back on the list to watch', () async {
    await world.watch('Heat', progress: 0.99);
    world.lists.kinds[UserListKind.watchLater] = [favorite('Heat')];
    expect(titles(), ['Heat']);
  });

  test('watched and dropped lists are left alone', () async {
    await world.save('Watched');
    await world.save('Dropped');
    await world.save('Alien');
    world.lists.kinds[UserListKind.watched] = [favorite('Watched')];
    world.lists.kinds[UserListKind.dropped] = [
      favorite('Dropped', provider: 'other'),
    ];
    expect(titles(), ['Alien']);
  });

  test('a private title is nowhere, from any source', () async {
    await world.private.add(favorite('Secret'));
    world.download('Secret');
    final home = homeOf({
      'Popular': [movie('Secret', provider: 'other'), movie('Alien')],
    });
    expect(titles(more: world.pool.rails(home)), ['Alien']);
  });

  test('a title made private is forgotten where it was passed', () async {
    await world.store.pass('secret');
    await world.store.pass('heat');
    await world.private.add(favorite('Secret'));
    await world.pool.forgetPrivate();
    expect(world.store.passed.keys, ['heat']);
  });

  test('sources for adults, unknown ones and ones that are down', () async {
    world.providers.providers = [
      source('src'),
      source('adult', nsfw: true),
      source('down'),
    ];
    world.health.down.add('down');
    await world.save('Fine');
    await world.save('Adult', provider: 'adult');
    await world.save('Gone', provider: 'uninstalled');
    await world.save('Down', provider: 'down');
    world.download('Down but here', provider: 'down');
    expect(titles(), unorderedEquals(['Fine', 'Down but here']));

    world.hive.adult = true;
    expect(titles(), unorderedEquals(['Fine', 'Down but here', 'Adult']));
  });

  test('the readers\' titles are not an evening film', () async {
    await world.save('Manga', provider: 'cat:anilist-manga');
    expect(titles(), isEmpty);
  });

  test('rows of Home say film or series, and their genre', () {
    final rails = world.pool.rails(
      homeOf({
        'Popular movies': [movie('A')],
        'Comedy': [movie('B', category: 'tv', rating: 84)],
        'My List': [movie('C')],
      }),
    );
    expect([for (final t in rails) t.movie.title], ['A', 'B']);
    expect(rails[0].kind, TonightKind.film);
    expect(rails[0].genres, isNull);
    expect(rails[1].kind, TonightKind.series);
    expect(rails[1].genres, {'Comedy'});
    expect(rails[1].movie.rating, 8.4);
  });

  test('a catalogue title is known by the page it is watched on', () async {
    world.catalogues.links['https://tmdb/1'] = const CatalogueLink(
      providerId: 'src',
      providerName: 'Source',
      contentUrl: 'https://src/heat',
    );
    await world.watch('Тепло', url: 'https://src/heat', progress: 1);
    await world.myList.add(favorite('Heat', provider: 'cat:tmdb'));
    world.catalogues.links[urlOf('Heat', 'cat:tmdb')] =
        world.catalogues.links['https://tmdb/1']!;
    expect(titles(), isEmpty);
  });

  test('titles like the finished ones, and never like a private one', () async {
    await world.watch('Heat', progress: 1);
    await world.watch('Secret', progress: 1, provider: 'other');
    await world.private.add(favorite('Secret'));
    world.detail.pages[urlOf('Heat')] = page(
      'Heat',
      related: ['Ronin', 'Heat'],
    );
    final like = await world.pool.likeFinished();
    expect(world.detail.asked, [urlOf('Heat')]);
    expect(titles(more: like), ['Ronin']);
    expect((pick(more: like).single.reason as LikeReason).title, 'Heat');
  });

  test('a genre page that does not answer is not an empty one', () async {
    world.home.genrePages['comedy'] = [movie('Up', rating: 8)];
    expect(await world.pool.genrePage(genre('comedy')), hasLength(1));
    expect(await world.pool.genrePage(genre('drama')), isNull);
    world.health.down.add('src');
    world.home.asked.clear();
    expect(await world.pool.genrePage(genre('comedy')), isNull);
    expect(world.home.asked, isEmpty);
  });

  test('a saved title learns its year, score and genres', () async {
    await world.save('Heat');
    world.detail.pages[urlOf('Heat')] = page(
      'Heat',
      year: 1995,
      score: 8.3,
      genres: ['Crime'],
    );
    final known = await world.pool.learn(pick().single);
    expect(known!.movie.year, 1995);
    expect(known.genres, {'Crime'});
    expect(pick().single.movie.rating, 8.3, reason: 'and is remembered');
  });

  test('a child sees their own list and nothing of the household', () async {
    ProfileScope.set(kids: true);
    await world.save('Mine');
    world.download('A parent\'s');
    await world.watch('Heat', progress: 1);
    expect(titles(), ['Mine']);
    expect(await world.pool.likeFinished(), isEmpty);
    expect(world.detail.asked, isEmpty);
  });
}
