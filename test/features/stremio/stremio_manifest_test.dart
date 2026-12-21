import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/stremio/domain/stremio_defaults.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';

import 'stremio_fakes.dart';

void main() {
  test('reads resources in both forms, with their own types and prefixes', () {
    final m = StremioManifest.parse(
      manifestJson(
        idPrefixes: ['tt'],
        resources: [
          'catalog',
          {
            'name': 'stream',
            'types': ['movie'],
            'idPrefixes': ['tt', 'kitsu:'],
          },
          {'name': 'subtitles'},
        ],
      ),
    );
    expect(m.offers('stream'), isTrue);
    expect(m.offers('meta'), isFalse);
    expect(m.accepts('stream', 'movie', 'tt1'), isTrue);
    expect(m.accepts('stream', 'movie', 'kitsu:7'), isTrue);
    expect(m.accepts('stream', 'series', 'tt1'), isFalse);
    // Nothing of its own: the manifest's types and prefixes.
    expect(m.accepts('subtitles', 'series', 'tt1:1:1'), isTrue);
    expect(m.accepts('subtitles', 'series', 'kitsu:7'), isFalse);
  });

  test('no id prefixes means any id', () {
    final m = StremioManifest.parse(manifestJson(resources: ['stream']));
    expect(m.accepts('stream', 'movie', 'anything'), isTrue);
    expect(m.prefixesOf('stream'), isEmpty);
  });

  test('knows what a catalogue can do', () {
    final m = StremioManifest.parse(
      manifestJson(
        catalogs: [
          catalogJson(
            'movie',
            'top',
            extra: [
              {
                'name': 'genre',
                'options': ['Action', 'Drama'],
              },
              {'name': 'search'},
              {'name': 'skip'},
            ],
          ),
          catalogJson(
            'movie',
            'found',
            extra: [
              {'name': 'search', 'isRequired': true},
            ],
          ),
          catalogJson(
            'movie',
            'year',
            extra: [
              {
                'name': 'genre',
                'isRequired': true,
                'options': ['2026', '2025'],
              },
            ],
          ),
          catalogJson(
            'series',
            'calendar',
            extra: [
              {'name': 'calendarVideosIds', 'isRequired': true},
            ],
          ),
        ],
      ),
    );
    final [top, found, year, calendar] = m.catalogs;
    expect((top.browsable, top.searchable, top.paged), (true, true, true));
    expect(top.genres, ['Action', 'Drama']);
    expect(top.defaultGenre, isNull);
    expect((found.browsable, found.searchable), (false, true));
    expect((year.browsable, year.defaultGenre), (true, '2026'));
    expect((calendar.browsable, calendar.searchable), (false, false));
  });

  test('the older short form of extra', () {
    final c = StremioCatalog.fromJson({
      'type': 'movie',
      'id': 'x',
      'extraSupported': ['search', 'genre', 'skip'],
      'extraRequired': ['search'],
      'genres': ['Drama'],
    })!;
    expect(c.browsable, isFalse);
    expect(c.searchable, isTrue);
    expect(c.paged, isTrue);
    expect(c.genres, ['Drama']);
  });

  test('survives being stored', () {
    final m = StremioManifest.parse(
      manifestJson(
        idPrefixes: ['tt'],
        resources: [
          'catalog',
          {
            'name': 'stream',
            'types': ['movie'],
          },
        ],
        catalogs: [
          catalogJson(
            'movie',
            'top',
            name: 'Popular',
            extra: [
              {
                'name': 'genre',
                'isRequired': true,
                'options': ['A'],
              },
            ],
          ),
        ],
        hints: {'configurable': true, 'p2p': true, 'adult': true},
      ),
    );
    final again = StremioManifest.parse(m.toJson());
    expect(again.toJson().toString(), m.toJson().toString());
    expect(again.catalogs.single.defaultGenre, 'A');
    expect((again.configurable, again.p2p, again.adult), (true, true, true));
    expect(again.accepts('stream', 'series', 'tt1'), isFalse);
  });

  test('refuses what is not a manifest', () {
    for (final json in <Object?>[
      null,
      'hello',
      <Object>[],
      <String, Object>{},
      {'id': 'a', 'name': 'No resources'},
      {
        'id': 'a',
        'resources': ['stream'],
      },
      {'id': 'a', 'name': 'Odd', 'resources': 'stream'},
    ]) {
      expect(
        () => StremioManifest.parse(json),
        throwsA(
          isA<StremioException>().having(
            (e) => e.kind,
            'kind',
            StremioErrorKind.notAddon,
          ),
        ),
        reason: '$json',
      );
    }
  });

  test('the built-in Cinemeta opens, searches and pages', () {
    final m = StremioDefaults.cinemeta.manifest;
    expect(m.catalogs.where((c) => c.searchable).map((c) => c.type).toSet(), {
      'movie',
      'series',
    });
    expect(m.accepts('meta', 'series', 'tt0108778'), isTrue);
    expect(m.offers('stream'), isFalse);
  });

  test('recommended addons are https and need no settings', () {
    final urls = StremioDefaults.recommended.map((r) => r.manifestUrl);
    expect(urls, isNotEmpty);
    for (final u in urls) {
      expect(Uri.parse(u).scheme, 'https');
      expect(Uri.parse(u).path, '/manifest.json');
    }
  });
}
