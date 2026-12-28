import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';

import 'stremio_fakes.dart';

void main() {
  Future<StremioBridge> bridge(
    FakeAddons web,
    List<StremioAddon> addons, {
    bool torrents = false,
    bool mkv = true,
    bool adult = false,
    Future<String?> Function(String)? youtube,
    void Function(String)? onPrivateLink,
  }) async => StremioBridge(
    client: fakeClient(web),
    store: await storeWith(addons),
    youtube: youtube,
    torrents: () => torrents,
    playsMatroska: () => mkv,
    adultAllowed: () => adult,
    onPrivateLink: onPrivateLink,
    label: (k) => k,
    now: () => DateTime(2026, 6),
  );

  StremioAddon films({
    String id = 'films',
    String? url,
    List<Object> resources = const ['catalog', 'meta', 'stream'],
    List<String>? idPrefixes,
    List<Map<String, dynamic>>? catalogs,
    Map<String, dynamic> hints = const {},
    bool enabled = true,
  }) => addonAt(
    url ?? 'https://$id.example/manifest.json',
    manifestJson(
      id: id,
      name: id,
      types: const ['movie', 'series', 'channel'],
      resources: resources,
      idPrefixes: idPrefixes,
      catalogs:
          catalogs ??
          [
            catalogJson(
              'movie',
              'top',
              name: 'Popular',
              extra: [
                {'name': 'search'},
                {
                  'name': 'genre',
                  'options': ['Drama', '2026'],
                },
                {'name': 'skip'},
              ],
            ),
            catalogJson(
              'series',
              'top',
              name: 'Popular',
              extra: [
                {'name': 'search'},
                {'name': 'skip'},
              ],
            ),
          ],
      hints: hints,
    ),
    enabled: enabled,
  );

  StremioAddon streamsOnly(String id, {String? url}) => films(
    id: id,
    url: url,
    resources: const ['stream'],
    idPrefixes: const ['tt'],
    catalogs: const [],
  );

  Map<String, dynamic> meta(String id, String name) => {
    'id': id,
    'type': 'movie',
    'name': name,
    'poster': 'https://img.example/$id.jpg',
    'releaseInfo': '1999',
  };

  Map<String, dynamic> direct(String url, {String name = ''}) => {
    'name': name,
    'url': url,
  };

  group('which addons are sources', () {
    test('catalogues and streams are; subtitles alone are not', () async {
      final b = await bridge(FakeAddons(), [
        films(id: 'a'),
        streamsOnly('b'),
        films(id: 'c', resources: ['subtitles'], catalogs: const []),
        films(id: 'off', enabled: false),
      ]);
      final list = b.listProviders();
      expect([for (final p in list) p['id']], ['st:a', 'st:b']);
      expect(list.first['browseOnly'], isFalse);
      expect(list.first['group'], 'stremio');
    });

    test('a list with nothing to play it says so, until one can', () async {
      final titles = films(
        id: 'titles',
        resources: const ['catalog', 'meta'],
        idPrefixes: const ['tt'],
      );
      final alone = await bridge(FakeAddons(), [titles]);
      expect(alone.listProviders().single['browseOnly'], isTrue);
      final both = await bridge(FakeAddons(), [titles, streamsOnly('s')]);
      expect(both.listProviders().first['browseOnly'], isFalse);
    });

    test('an 18+ addon stays away while 18+ is off', () async {
      final adult = films(id: 'x', hints: const {'adult': true});
      final off = await bridge(FakeAddons(), [adult]);
      expect(off.listProviders(), isEmpty);
      expect((await off.getMainPage('st:x'))['error'], isNotNull);
      final on = await bridge(FakeAddons(), [adult], adult: true);
      expect(on.listProviders(), hasLength(1));
    });
  });

  group('home and lists', () {
    test('one row per catalogue; a failing one is left out', () async {
      final web = FakeAddons({
        'films.example/catalog/movie/top.json': {
          'metas': [meta('tt1', 'One &amp; Only'), meta('tt1', 'Twice')],
        },
        'films.example/catalog/series/top.json': 500,
      });
      final page = await (await bridge(web, [films()])).getMainPage('st:films');
      final sections = page['sections'] as List;
      expect(sections, hasLength(1));
      expect(sections.single['label'], 'Popular · search.movies');
      expect(sections.single['viewAll'], {
        'type': 'st',
        'slug': 'cat:movie/top',
      });
      final card = (sections.single['items'] as List).single as Map;
      expect(card['title'], 'One & Only');
      expect(card['contentUrl'], 'movie/tt1');
      expect(card['year'], 1999);
      expect(card['provider'], 'st:films');
      expect(page['error'], isNull);
    });

    test('all failing gives the reason', () async {
      final b = await bridge(
        FakeAddons({
          'films.example/catalog/movie/top.json': 500,
          'films.example/catalog/series/top.json': 500,
        }),
        [films()],
      );
      expect(
        (await b.getMainPage('st:films'))['error'],
        'stremio.error_server (500)',
      );
    });

    test('an addon that has only streams shows the Cinemeta lists', () async {
      final web = FakeAddons({
        'v3-cinemeta.strem.io/catalog/movie/top.json': {
          'metas': [meta('tt1', 'One')],
        },
      });
      final b = await bridge(web, [streamsOnly('s')]);
      final page = await b.getMainPage('st:s');
      final card = ((page['sections'] as List).first['items'] as List).first;
      expect(card['provider'], 'st:s');
      expect(web.asked('v3-cinemeta.strem.io/catalog/movie/top.json'), 1);
    });

    test('the next page skips what the last one really held', () async {
      final web = FakeAddons();
      for (final (skip, ids) in [
        ('', ['a', 'b', 'c']),
        ('/skip=3', ['d', 'e']),
        ('/skip=5', <String>[]),
      ]) {
        web.routes['films.example/catalog/movie/top$skip.json'] = {
          'metas': [for (final i in ids) meta(i, i)],
        };
      }
      final b = await bridge(web, [films()]);
      Future<(int, int)> page(int n) async {
        final r = await b.getSection('st:films', 'cat:movie/top', page: n);
        return ((r['items'] as List).length, r['totalPages'] as int);
      }

      expect(await page(1), (3, 2));
      expect(await page(2), (2, 3));
      expect(await page(3), (0, 3));
    });

    test('an addon that ignores skip does not repeat for ever', () async {
      final same = {
        'metas': [meta('a', 'a')],
      };
      final b = await bridge(
        FakeAddons({
          'films.example/catalog/movie/top.json': same,
          'films.example/catalog/movie/top/skip=1.json': same,
        }),
        [films()],
      );
      await b.getSection('st:films', 'cat:movie/top');
      final second = await b.getSection('st:films', 'cat:movie/top', page: 2);
      expect(second['items'], isEmpty);
      expect(second['totalPages'], 2);
    });

    test('genres without the years, and a genre page', () async {
      final web = FakeAddons({
        'films.example/catalog/movie/top/genre=Drama.json': {
          'metas': [meta('tt1', 'Sad')],
        },
      });
      final b = await bridge(web, [films()]);
      expect(
        [for (final g in await b.genres('st:films')) g['slug']],
        ['Drama'],
      );
      final page = await b.getSection('st:films', 'genre:Drama');
      expect((page['items'] as List).single['title'], 'Sad');
    });

    test('search mixes films and series and forgives one failure', () async {
      final web = FakeAddons({
        'films.example/catalog/movie/top/search=tom%20%26%20jerry.json': {
          'metas': [meta('tt1', 'Film'), meta('tt2', 'Film 2')],
        },
        'films.example/catalog/series/top/search=tom%20%26%20jerry.json': {
          'metas': [
            {...meta('tt3', 'Series'), 'type': 'series'},
          ],
        },
      });
      final b = await bridge(web, [films()]);
      final res = await b.search('st:films', 'tom & jerry');
      expect(
        [for (final i in res['items'] as List) i['contentUrl']],
        ['movie/tt1', 'series/tt3', 'movie/tt2'],
      );
      web.routes.remove(
        'films.example/catalog/series/top/search=tom%20%26%20jerry.json',
      );
      final again = await (await bridge(web, [
        films(),
      ])).search('st:films', 'tom & jerry');
      expect(again['items'], hasLength(2));
      expect(again['error'], isNull);
    });
  });

  group('a title', () {
    Future<Map<String, dynamic>> load(
      String type,
      Map<String, dynamic> body,
    ) async => (await bridge(
      FakeAddons({
        'films.example/meta/$type/x1.json': {
          'meta': {'id': 'x1', 'type': type, 'name': 'X', ...body},
        },
      }),
      [films()],
    )).load('st:films', '$type/x1');

    test('a film is one playable item', () async {
      final d = await load('movie', {
        'cast': ['Conan O&apos;Brien'],
        'genres': ['Drama'],
        'runtime': '96 min',
        'trailers': [
          {'source': 'abc', 'type': 'Trailer'},
        ],
      });
      expect(d['isSerial'], isFalse);
      expect((d['episodes'] as List).single['mediaRef'], 'movie/x1');
      expect((d['cast'] as List).single['name'], "Conan O'Brien");
      expect(d['extra'], {
        'trailer': {'youtubeId': 'abc'},
      });
    });

    test('a series gets seasons, without what is not out yet', () async {
      final d = await load('series', {
        'videos': [
          {'id': 'x1:0:1', 'season': 0, 'episode': 1, 'title': 'Special'},
          {
            'id': 'x1:1:1',
            'season': 1,
            'number': 1,
            'name': 'Pilot',
            'released': '2024-01-05T00:00:00.000Z',
            'thumbnail': 'https://img.example/e1.jpg',
          },
          {
            'id': 'x1:1:2',
            'season': 1,
            'episode': 2,
            'title': 'Later',
            'released': '2027-01-01T00:00:00.000Z',
          },
        ],
      });
      expect(d['isSerial'], isTrue);
      final eps = d['episodes'] as List;
      expect(
        [for (final e in eps) (e['season'], e['episode'])],
        [(0, 1), (1, 1)],
      );
      expect(eps.last['label'], 'Pilot');
      expect(eps.last['mediaRef'], 'series/x1/x1%3A1%3A1');
      expect(eps.last['airdate'], '2024-01-05');
      expect(eps.last['image'], 'https://img.example/e1.jpg');
    });

    test('a channel counts its uploads from the oldest', () async {
      final d = await load('channel', {
        'videos': [
          {'id': 'v:new', 'title': 'New', 'released': '2026-03-01T00:00:00Z'},
          {'id': 'v:old', 'title': 'Old', 'released': '2025-03-01T00:00:00Z'},
        ],
      });
      expect(
        [for (final e in d['episodes'] as List) (e['episode'], e['label'])],
        [(1, 'Old'), (2, 'New')],
      );
    });

    test(
      'Cinemeta answers for an IMDb id its own addon has no page for',
      () async {
        final web = FakeAddons({
          'v3-cinemeta.strem.io/meta/movie/tt5.json': {
            'meta': meta('tt5', 'From Cinemeta'),
          },
        });
        final d = await (await bridge(web, [
          streamsOnly('s'),
        ])).load('st:s', 'movie/tt5');
        expect(d['title'], 'From Cinemeta');
        expect(d['provider'], 'st:s');
      },
    );

    test('an unknown title and a removed addon explain themselves', () async {
      final b = await bridge(FakeAddons(), [films()]);
      expect(
        (await b.load('st:films', 'movie/nope'))['error'],
        'stremio.error_no_title',
      );
      expect(
        (await b.load('st:gone', 'movie/tt1'))['error'],
        'stremio.error_addon_removed',
      );
    });
  });

  group('playing', () {
    test(
      'every addon is asked, this one first; a broken one is skipped',
      () async {
        final web = FakeAddons({
          'b.example/stream/movie/tt1.json': {
            'streams': [
              direct('https://v.example/b.mp4', name: '720p'),
              {
                'url': 'https://v.example/b2.mp4',
                'behaviorHints': {
                  'proxyHeaders': {
                    'request': {'Referer': 'https://b.example/'},
                  },
                },
              },
            ],
          },
          'a.example/stream/movie/tt1.json': {
            'streams': [direct('https://v.example/a.mp4', name: '1080p')],
          },
          'c.example/stream/movie/tt1.json': 500,
        });
        final b = await bridge(web, [
          streamsOnly('a'),
          streamsOnly('b'),
          streamsOnly('c'),
        ]);
        final r = await b.loadLinks('st:b', 'movie/tt1');
        final sources = r['videoSources'] as List;
        expect(
          [for (final s in sources) s['videoUrl']],
          [
            'https://v.example/b.mp4',
            'https://v.example/b2.mp4',
            'https://v.example/a.mp4',
          ],
        );
        expect(sources.first['isDefault'], isTrue);
        expect(sources[1]['headers'], {'Referer': 'https://b.example/'});
        expect(r['videoUrl'], 'https://v.example/b.mp4');
      },
    );

    test('an episode is asked for by its own id', () async {
      final web = FakeAddons({
        'a.example/stream/series/tt1%3A1%3A2.json': {
          'streams': [direct('https://v.example/e2.mp4')],
        },
      });
      final r = await (await bridge(web, [
        streamsOnly('a'),
      ])).loadLinks('st:a', 'series/tt1/tt1%3A1%3A2');
      expect(r['videoUrl'], 'https://v.example/e2.mp4');
    });

    test('a slow addon does not hold up the first answer for long', () {
      fakeAsync((async) {
        final web = FakeAddons({
          'a.example/stream/movie/tt1.json': {
            'streams': [direct('https://v.example/a.mp4')],
          },
          'b.example/stream/movie/tt1.json': Completer<Object?>().future,
        });
        Map<String, dynamic>? result;
        bridge(
          web,
          [streamsOnly('a'), streamsOnly('b')],
        ).then((b) => b.loadLinks('st:a', 'movie/tt1')).then((r) => result = r);
        async.elapse(const Duration(seconds: 3));
        expect(result, isNull);
        async.elapse(const Duration(seconds: 5));
        expect(result!['videoUrl'], 'https://v.example/a.mp4');
        async.elapse(const Duration(minutes: 1));
      });
    });

    test('torrents only where the engine is, and after direct links', () async {
      final web = FakeAddons({
        'a.example/stream/movie/tt1.json': {
          'streams': [
            {'infoHash': 'a' * 40, 'name': '4k'},
            direct('https://v.example/a.mp4'),
          ],
        },
        'a.example/stream/movie/tt2.json': {
          'streams': [
            {'infoHash': 'b' * 40},
          ],
        },
      });
      final phone = await bridge(web, [streamsOnly('a')], torrents: true);
      final r = await phone.loadLinks('st:a', 'movie/tt1');
      expect(
        [for (final s in r['videoSources'] as List) s['videoUrl']],
        ['https://v.example/a.mp4', startsWith('magnet:?xt=urn:btih:aaaa')],
      );
      final iphone = await bridge(web, [streamsOnly('a')]);
      final only = await iphone.loadLinks('st:a', 'movie/tt2');
      expect(only['videoSources'], isEmpty);
      expect(only['error'], 'stremio.error_only_torrents');
    });

    test('mkv is left out where nothing plays it, and says so', () async {
      final web = FakeAddons({
        'a.example/stream/movie/tt1.json': {
          'streams': [direct('https://v.example/a.mkv')],
        },
      });
      final r = await (await bridge(web, [
        streamsOnly('a'),
      ], mkv: false)).loadLinks('st:a', 'movie/tt1');
      expect(r['error'], 'stremio.error_only_mkv');
    });

    test(
      'YouTube is resolved, and a page elsewhere is offered as a link',
      () async {
        final web = FakeAddons({
          'a.example/stream/movie/tt1.json': {
            'streams': [
              {'ytId': 'dQw4w9WgXcQ'},
            ],
          },
          'a.example/stream/movie/tt2.json': {
            'streams': [
              {'name': 'Shop', 'externalUrl': 'https://shop.example/tt2'},
            ],
          },
        });
        final b = await bridge(web, [
          streamsOnly('a'),
        ], youtube: (id) async => 'https://yt.example/$id');
        expect(
          (await b.loadLinks('st:a', 'movie/tt1'))['videoUrl'],
          'https://yt.example/dQw4w9WgXcQ',
        );
        final out = await b.loadLinks('st:a', 'movie/tt2');
        expect(out['error'], 'stremio.only_external');
        final link = (out['externalLinks'] as List).single as ExternalLink;
        expect((link.label, link.url), ('Shop', 'https://shop.example/tt2'));
      },
    );

    test('a YouTube video that cannot be had is offered on YouTube', () async {
      final web = FakeAddons({
        'a.example/stream/movie/tt1.json': {
          'streams': [
            {'ytId': 'dQw4w9WgXcQ'},
          ],
        },
      });
      final refused = await bridge(web, [streamsOnly('a')]);
      final page = await refused.loadLinks('st:a', 'movie/tt1');
      expect(page['error'], 'stremio.error_youtube');
      expect(
        ((page['externalLinks'] as List).single as ExternalLink).url,
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      );
      expect(await refused.hasStreams('st:a', 'movie/tt1'), isFalse);
      final had = await bridge(web, [
        streamsOnly('a'),
      ], youtube: (id) async => 'https://yt.example/$id');
      expect(await had.hasStreams('st:a', 'movie/tt1'), isTrue);
    });

    test('and it does not cut the other addons short', () {
      fakeAsync((async) {
        final late = Completer<Object?>();
        final web = FakeAddons({
          'a.example/stream/movie/tt1.json': {
            'streams': [
              {'ytId': 'dQw4w9WgXcQ'},
            ],
          },
          'b.example/stream/movie/tt1.json': late.future,
        });
        Map<String, dynamic>? result;
        bridge(
          web,
          [streamsOnly('a'), streamsOnly('b')],
        ).then((b) => b.loadLinks('st:a', 'movie/tt1')).then((r) => result = r);
        async.elapse(const Duration(seconds: 12));
        expect(result, isNull);
        late.complete({
          'streams': [direct('https://v.example/b.mp4')],
        });
        async.elapse(const Duration(seconds: 1));
        expect(result!['videoUrl'], 'https://v.example/b.mp4');
      });
    });

    test('subtitles come from the stream first, then the addons', () async {
      final web = FakeAddons({
        'a.example/stream/movie/tt1.json': {
          'streams': [
            {
              'url': 'https://v.example/a.mp4',
              'subtitles': [
                {'lang': 'eng', 'url': 'https://s.example/own.srt'},
              ],
            },
          ],
        },
        'subs.example/subtitles/movie/tt1.json': {
          'subtitles': [
            {'lang': 'eng', 'url': 'https://s.example/other.srt'},
          ],
        },
      });
      final r = await (await bridge(web, [
        streamsOnly('a'),
        films(id: 'subs', resources: ['subtitles'], catalogs: const []),
      ])).loadLinks('st:a', 'movie/tt1');
      expect(
        [for (final s in r['subtitles'] as List) s['file']],
        ['https://s.example/own.srt', 'https://s.example/other.srt'],
      );
    });

    test('links of a configured addon are reported as private', () async {
      final hidden = <String>[];
      final web = FakeAddons({
        'a.example/s3cretkey/stream/movie/tt1.json': {
          'streams': [direct('https://v.example/s3cretkey/a.mp4')],
        },
        'b.example/stream/movie/tt1.json': {
          'streams': [direct('https://v.example/b.mp4')],
        },
        'subs.example/k3y/subtitles/movie/tt1.json': {
          'subtitles': [
            {'lang': 'eng', 'url': 'https://s.example/mine.srt'},
          ],
        },
        'open.example/subtitles/movie/tt1.json': {
          'subtitles': [
            {'lang': 'eng', 'url': 'https://s.example/open.srt'},
          ],
        },
      });
      StremioAddon subtitles(String id, String url) =>
          films(id: id, url: url, resources: ['subtitles'], catalogs: const []);
      final b = await bridge(web, [
        streamsOnly('a', url: 'https://a.example/s3cretkey/manifest.json'),
        streamsOnly('b'),
        subtitles('subs', 'https://subs.example/k3y/manifest.json'),
        subtitles('open', 'https://open.example/manifest.json'),
      ], onPrivateLink: hidden.add);
      final r = await b.loadLinks('st:a', 'movie/tt1');
      expect(r['subtitles'], hasLength(2));
      expect(hidden, [
        'https://v.example/s3cretkey/a.mp4',
        'https://s.example/mine.srt',
      ]);
    });

    test('why there is nothing', () async {
      final none = await bridge(FakeAddons(), [
        films(resources: ['catalog', 'meta'], idPrefixes: ['tt']),
      ]);
      expect(
        (await none.loadLinks('st:films', 'movie/tt1'))['error'],
        'stremio.error_no_stream_addon',
      );
      final empty = await bridge(FakeAddons(), [streamsOnly('a')]);
      expect(
        (await empty.loadLinks('st:a', 'movie/tt1'))['error'],
        'stremio.error_no_streams',
      );
    });
  });

  test('a poster under the private address is not passed on', () async {
    final web = FakeAddons({
      'a.example/s3cretkey/catalog/movie/top.json': {
        'metas': [
          {
            ...meta('tt1', 'One'),
            'poster': 'https://a.example/s3cretkey/poster/tt1.jpg',
          },
        ],
      },
    });
    final b = await bridge(web, [
      films(id: 'a', url: 'https://a.example/s3cretkey/manifest.json'),
    ]);
    final page = await b.getMainPage('st:a');
    final card = ((page['sections'] as List).first['items'] as List).first;
    expect('$card', isNot(contains('s3cretkey')));
    expect(card['thumbnail'], contains('metahub.space'));
  });

  group('has streams of its own', () {
    final web = FakeAddons({
      'a.example/stream/movie/tt1.json': {
        'streams': [direct('https://v.example/a.mp4')],
      },
      'a.example/stream/series/tt2%3A2%3A5.json': {
        'streams': [direct('https://v.example/s2e5.mp4')],
      },
      'v3-cinemeta.strem.io/meta/series/tt2.json': {
        'meta': {
          'id': 'tt2',
          'name': 'Two',
          'videos': [
            {'id': 'tt2:1:1', 'season': 1, 'episode': 1},
            {'id': 'tt2:2:5', 'season': 2, 'episode': 5},
          ],
        },
      },
    });

    test('for a film and for the very episode', () async {
      final b = await bridge(web, [streamsOnly('a'), streamsOnly('b')]);
      expect(await b.hasStreams('st:a', 'movie/tt1'), isTrue);
      expect(await b.hasStreams('st:b', 'movie/tt1'), isFalse);
      expect(
        await b.hasStreams('st:a', 'series/tt2', season: 2, episode: 5),
        isTrue,
      );
      expect(await b.hasStreams('st:a', 'series/tt2'), isFalse);
      expect(await b.hasStreams('st:gone', 'movie/tt1'), isFalse);
    });
  });
}
