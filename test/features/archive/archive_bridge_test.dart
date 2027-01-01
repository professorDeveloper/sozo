import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/archive/data/archive_client.dart';
import 'package:soplay/features/archive/domain/archive_posters.dart';

import 'archive_fakes.dart';

List<Map<String, dynamic>> _list(Object? v) =>
    (v as List).cast<Map<String, dynamic>>();

void main() {
  late FakeArchive web;

  setUp(() {
    web = FakeArchive(
      searches: {'collection:': fixture('search')},
      items: {
        'Sita_Sings_the_Blues': fixture('qualities'),
        'Tih-Minh': fixture('serial'),
        'CosmosLaundromatFirstCycle': fixture('subtitles'),
        'RTTLD01': fixture('titled_chapters'),
        'PrivateL1947': fixture('prelinger'),
      },
    );
  });

  test('the source has a name, an icon of its own and one line of words', () {
    final p = bridgeOf(web).provider();
    expect(p['id'], 'ia:archive');
    expect(p['name'], 'Internet Archive');
    expect(p['icon'], 'assets/icons/film_archive.svg');
    expect(p['description'], 'archive.description');
  });

  group('home', () {
    test('fills the banner with films that have a poster', () async {
      final answer = fixture('search');
      final docs = (answer['response'] as Map)['docs'] as List;
      for (final identifier in ArchivePosters.identifiers.take(6)) {
        docs.add({
          ...docs.first as Map,
          'identifier': identifier,
          'title': identifier,
        });
      }
      web = FakeArchive(searches: {'collection:': answer});
      final home = await bridgeOf(web).getMainPage();
      final ids = _list(home['banner']).map((c) => c['externalId'] as String?);
      expect(ids.toSet(), hasLength(6));
      expect(ids, everyElement(predicate(ArchivePosters.has)));
    });

    test('has a banner and rows of cards', () async {
      final home = await bridgeOf(web).getMainPage();
      final sections = _list(home['sections']);
      expect(home['error'], isNull);
      expect(home['banner'], hasLength(6));
      expect(sections.first['key'], 'ia-popular');
      expect(sections.map((s) => s['label']), contains('archive.silent'));
      expect(
        web.asked.length,
        sections.length,
        reason: 'one request for each row',
      );

      final card = _list(sections.first['items']).first;
      expect(card['title'], 'The Phantom of the Opera');
      expect(card['year'], 1925);
      expect(card['provider'], 'ia:archive');
      expect(
        card['contentUrl'],
        'https://archive.org/details/ThePhantomoftheOpera',
      );
      expect(
        card['thumbnail'],
        'https://archive.org/services/img/ThePhantomoftheOpera',
      );
    });

    test('leaves out what the rule refuses', () async {
      final home = await bridgeOf(web).getMainPage();
      final titles = _list(_list(home['sections']).first['items']);
      expect(titles, hasLength(9));
      expect(
        titles.map((c) => c['title']),
        isNot(contains(contains('Nation'))),
      );
    });

    test('is kept, and asked again after a while', () async {
      var now = today;
      final bridge = bridgeOf(web, now: () => now);
      await bridge.getMainPage();
      final first = web.asked.length;
      await bridge.getMainPage();
      expect(web.asked.length, first);
      now = now.add(const Duration(hours: 7));
      await bridge.getMainPage();
      expect(web.asked.length, first * 2);
    });

    test('a site that is down is asked a few times, not once a row', () async {
      web.searches = {'collection:': 503};
      final home = await bridgeOf(web).getMainPage();
      expect(home['error'], 'archive.error_busy');
      expect(web.asked.length, lessThanOrEqualTo(4));
    });

    test('one row that fails does not take the others with it', () async {
      web.searches = {
        'collection:Film_Noir': 500,
        'collection:': fixture('search'),
      };
      final home = await bridgeOf(web).getMainPage();
      final keys = _list(home['sections']).map((s) => s['key']);
      expect(keys, isNot(contains('ia-noir')));
      expect(keys, contains('ia-silent'));
    });
  });

  test('a check asks for one row only', () async {
    final home = await bridgeOf(web).probe();
    expect(_list(home['sections']).single['items'], isNotEmpty);
    expect(web.asked, hasLength(1));
  });

  group('see all', () {
    test('knows how many pages there are', () async {
      final page = await bridgeOf(web).getSection('silent', page: 2);
      expect(page['page'], 2);
      expect(page['totalPages'], 8, reason: '301 films, 40 a page');
      expect(web.asked.single.queryParameters['page'], '2');
    });

    test('a genre is a row under another name', () async {
      final bridge = bridgeOf(web);
      expect(
        bridge.genres().map((g) => g['slug']),
        containsAll(['western', 'war', 'silent']),
      );
      await bridge.getSection('genre:western');
      expect(
        web.asked.single.queryParameters['q'],
        contains('subject:western'),
      );
    });

    test('an unknown row says so', () {
      final bridge = bridgeOf(web);
      expect(
        bridge
            .getSection('nothing')
            .catchError((Object e) => throw StateError(bridge.describe(e))),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'archive.error_not_found',
          ),
        ),
      );
    });
  });

  group('search', () {
    test('goes by the words, inside the rule', () async {
      final found = await bridgeOf(web).search('Phantom opera');
      expect(_list(found['items']).first['title'], 'The Phantom of the Opera');
      final q = web.asked.single.queryParameters['q']!;
      expect(q, contains('title:phantom*'));
      expect(q, contains('title:opera*'));
      expect(q, contains('mediatype:movies'));
    });

    test('each word may be in another field, and a year is one', () {
      expect(
        ArchiveBridge.searchQuery('Keaton 1922'),
        '(title:keaton* OR creator:keaton* OR subject:keaton*) AND '
        '(title:1922* OR creator:1922* OR subject:1922* OR year:1922)',
      );
    });

    test('nothing typed is read as an instruction', () {
      expect(
        ArchiveBridge.searchQuery('x") OR mediatype:(texts'),
        allOf(contains('title:"or"'), contains('title:"mediatype:(texts"')),
      );
      expect(ArchiveBridge.searchQuery('NOT film'), startsWith('(title:not*'));
      expect(ArchiveBridge.searchQuery('***'), isEmpty);
    });

    test('nothing to look for asks nothing', () async {
      final found = await bridgeOf(web).search('  ?! ');
      expect(found['items'], isEmpty);
      expect(web.asked, isEmpty);
    });

    test('a failure is said, not shown as no results', () async {
      web.searches = {'title:': 500};
      final found = await bridgeOf(web).search('chaplin');
      expect(found['items'], isEmpty);
      expect(found['error'], 'archive.error_server');
    });
  });

  group('a title', () {
    test('a film has its facts in clean text and one entry', () async {
      final d = await bridgeOf(
        web,
      ).load('https://archive.org/details/Sita_Sings_the_Blues');
      expect(d['title'], 'Sita Sings the Blues');
      expect(d['year'], 2008);
      expect(d['type'], 'Movie');
      expect(d['isSerial'], isFalse);
      expect(d['director'], 'Nina Paley');
      expect(d['duration'], '1h 21m');
      expect(d['description'], isNot(contains('<')));
      expect(_list(d['episodes']).single['mediaRef'], 'Sita_Sings_the_Blues');
    });

    test('a serial has its chapters as episodes', () async {
      final d = await bridgeOf(web).load('Tih-Minh');
      final episodes = _list(d['episodes']);
      expect(d['isSerial'], isTrue);
      expect(episodes, hasLength(7));
      expect(episodes.map((e) => e['episode']), [1, 2, 3, 4, 5, 6, 7]);
      expect(episodes.first['label'], 'archive.part 1');
      expect(episodes.map((e) => e['mediaRef']).toSet(), hasLength(7));
    });

    test('the rule holds for a title opened by its address', () async {
      final bridge = bridgeOf(web);
      final d = await bridge.load('https://archive.org/details/RTTLD01');
      expect(d['title'], isNull);
      expect(d['error'], 'archive.error_not_offered');
      final links = await bridge.loadLinks('RTTLD01');
      expect(links['videoSources'], isEmpty);
      expect(links['error'], 'archive.error_not_offered');
    });

    test('one that is gone, and an address of another site', () async {
      final bridge = bridgeOf(web);
      expect((await bridge.load('Gone'))['error'], 'archive.error_not_found');
      final other = await bridge.load('https://example.com/details/Sintel');
      expect(other['error'], 'archive.error_not_found');
      expect(web.asked, hasLength(1), reason: 'the other site is not asked');
    });

    test('details and playback share one request', () async {
      final bridge = bridgeOf(web);
      await Future.wait([bridge.load('Tih-Minh'), bridge.load('Tih-Minh')]);
      await bridge.loadLinks('Tih-Minh');
      expect(web.asked, hasLength(1));
    });
  });

  group('playback', () {
    test('offers the qualities as plain files', () async {
      final links = await bridgeOf(web).loadLinks('Sita_Sings_the_Blues');
      final sources = _list(links['videoSources']);
      expect(sources.map((s) => s['height']), [1080, 720, 480, 360, 240, 144]);
      expect(
        sources.where((s) => s['isDefault'] == true).single['height'],
        720,
      );
      expect(sources.map((s) => s['type']).toSet(), {'mp4'});
      expect(
        links['videoUrl'],
        'https://archive.org/download/Sita_Sings_the_Blues/'
        'Sita_Sings_the_Blues_720p.mp4',
      );
      expect(links['headers'], isEmpty);
    });

    test('a name with spaces and brackets is a valid address', () async {
      final links = await bridgeOf(web).loadLinks('CosmosLaundromatFirstCycle');
      final url = links['videoUrl'] as String;
      expect(url, isNot(contains(' ')));
      expect(
        Uri.parse(url).pathSegments.last,
        'Cosmos Laundromat - First Cycle (1080p).mp4',
      );
    });

    test('subtitle files become tracks, named in their language', () async {
      final links = await bridgeOf(web).loadLinks('CosmosLaundromatFirstCycle');
      final tracks = _list(links['subtitles']);
      expect(tracks.map((t) => t['label']), [
        'English',
        'Español',
        'Français',
        'Italiano',
      ]);
      expect(tracks.first['file'], endsWith('1080p.en.srt'));
    });

    test('a chapter plays its own file', () async {
      final bridge = bridgeOf(web);
      final episodes = _list((await bridge.load('Tih-Minh'))['episodes']);
      final links = await bridge.loadLinks(episodes[2]['mediaRef'] as String);
      expect(links['videoUrl'], endsWith('/Tih-Minh/Tih-Minh.03.mp4'));
    });
  });

  group('the client', () {
    test('asks with a plain GET and no key', () async {
      await bridgeOf(web).load('Tih-Minh');
      final request = web.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.host, 'archive.org');
      expect(
        request.headers.keys.map((k) => k.toLowerCase()),
        isNot(anyElement(anyOf('authorization', 'cookie'))),
      );
    });

    test('stays away for a while after being told to', () async {
      var now = today;
      web.items = {'a': 429};
      final client = clientOf(web, now: () => now);
      Future<ArchiveErrorKind?> kind(String id) => client
          .item(id)
          .then<ArchiveErrorKind?>((_) => null)
          .catchError((Object e) => (e as ArchiveException).kind);
      expect(await kind('a'), ArchiveErrorKind.busy);
      expect(await kind('b'), ArchiveErrorKind.busy);
      expect(web.asked, hasLength(1));
      now = now.add(const Duration(seconds: 31));
      expect(await kind('b'), ArchiveErrorKind.notFound);
      expect(web.asked, hasLength(2));
    });

    test('a failure is not kept', () async {
      web.items = {'Tih-Minh': 500};
      final client = clientOf(web);
      await expectLater(
        client.item('Tih-Minh'),
        throwsA(isA<ArchiveException>()),
      );
      web.items = {'Tih-Minh': fixture('serial')};
      expect((await client.item('Tih-Minh')).item.title, 'Tih-Minh');
    });

    test('says what went wrong', () async {
      Future<String> error(Object answer) async {
        web.items = {'x': answer};
        final d = await bridgeOf(web).load('x');
        return d['error'] as String;
      }

      expect(await error(500), 'archive.error_server');
      expect(await error(503), 'archive.error_busy');
      expect(await error(const {'is_dark': true}), 'archive.error_not_found');
      expect(
        await error(
          DioException.connectionError(
            requestOptions: RequestOptions(),
            reason: 'no network',
          ),
        ),
        'archive.error_unreachable',
      );
      expect(
        await error(
          DioException.receiveTimeout(
            timeout: const Duration(seconds: 1),
            requestOptions: RequestOptions(),
          ),
        ),
        'archive.error_slow',
      );
    });

    test('an answer that is an error page is a failure', () async {
      web.searches = {
        'collection:': {'error': 'BACKEND_ERROR'},
      };
      final home = await bridgeOf(web).getMainPage();
      expect(home['error'], 'archive.error_server');
    });
  });
}
