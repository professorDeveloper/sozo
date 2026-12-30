import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/deeplink/deeplink_links.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/core/router/edition_redirect.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/entities/episodes_args.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/presentation/pages/actor_page.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/manga/domain/entities/reader_args.dart';

import 'edition_test.dart' show excludedProviders;

const _store = Edition(store: true);
const _full = Edition(store: false);

Map<String, Object> _opening(String provider) => {
  '/detail': DetailArgs(contentUrl: 'u', provider: provider),
  '/episodes': EpisodesArgs(title: 't', episodes: const [], provider: provider),
  '/player': PlayerArgs(title: 't', provider: provider, headers: const {}),
  '/reader': ReaderArgs(
    title: 't',
    provider: provider,
    contentUrl: 'u',
    chapters: const [],
    initialChapterIndex: 0,
  ),
  '/view-all': ViewAllEntity(
    slug: 's',
    type: 'movie',
    name: 'n',
    provider: provider,
  ),
  '/actor': ActorArgs(name: 'n', provider: provider),
};

const _closed = [
  '/cross-search',
  '/cross-search?q=film',
  '/torrents',
  '/live-tv',
  '/desktop-share',
  '/providers',
  '/providers/cloudstream',
  '/discord',
  '/link-tv?code=ABCD',
  '/tv-remote',
  '/trivia',
];

String? _asked(Edition edition, String location, [Object? extra]) =>
    editionRedirect(edition, Uri.parse(location), extra);

void main() {
  test('no page opens on a source this build does not have', () {
    for (final provider in excludedProviders) {
      _opening(provider).forEach((path, args) {
        final reason = '$path on $provider';
        expect(_asked(_store, path, args), '/unavailable', reason: reason);
        expect(_asked(_full, path, args), isNull, reason: reason);
      });
      expect(
        _asked(_store, '/detail?url=u&provider=$provider'),
        '/unavailable',
      );
    }
    for (final provider in ['jf:home', 'ia:archive', 'cat:tmdb']) {
      _opening(provider).forEach((path, args) {
        expect(_asked(_store, path, args), isNull, reason: '$path $provider');
      });
    }
  });

  test('a file on the phone plays, a web address passed as one does not', () {
    PlayerArgs file(String url) => PlayerArgs(
      title: 't',
      provider: 'local',
      headers: const {},
      movieUrl: url,
    );
    expect(_asked(_store, '/player', file('/var/mobile/film.mp4')), isNull);
    expect(_asked(_store, '/player', file('file:///film.mp4')), isNull);
    for (final url in ['https://x.test/a.m3u8', 'http://x.test/a.mp4']) {
      expect(_asked(_store, '/player', file(url)), '/unavailable');
      expect(_asked(_full, '/player', file(url)), isNull);
    }
  });

  test('closed pages, and the ones that stay', () {
    for (final path in _closed) {
      expect(_asked(_store, path), '/unavailable', reason: path);
      expect(_asked(_full, path), isNull, reason: path);
    }
    for (final path in [
      '/main',
      '/support',
      '/watch-services',
      '/watch-party',
      '/settings/privacy',
      '/unavailable',
    ]) {
      expect(_asked(_store, path), isNull, reason: path);
    }
  });

  test('closed pages are in the full app and not in this one', () {
    final paths = [
      for (final r in AppRouter.router.configuration.routes)
        if (r is GoRoute) r.path,
    ];
    for (final path in _closed) {
      final root = '/${Uri.parse(path).pathSegments.first}';
      expect(
        paths.any((p) => p == root || p.startsWith('$root/')),
        !kStoreEdition,
        reason: root,
      );
    }
  });

  test('links made by the full app', () {
    String? opens(String link, Edition edition) =>
        parseDeeplink(Uri.parse(link), edition: edition)?.location;

    for (final link in [
      'https://sozo.azamov.me/detail?url=u&provider=vidapi',
      'https://sozo.azamov.me/play?url=u&provider=cs%3AFilms&ep=2',
      'sozo://player?url=u&provider=an%3A1',
      'sozo://detail?url=u&provider=st%3Aaddon',
      'https://sozo.azamov.me/link/ABCD',
      'sozo://pair/ABCD',
    ]) {
      expect(opens(link, _store), '/unavailable', reason: link);
      expect(opens(link, _full), isNot('/unavailable'), reason: link);
    }
    expect(opens('sozo://detail?url=u&provider=jf%3Ahome', _store), '/detail');
    expect(opens('sozo://detail?url=u&provider=cat%3Atmdb', _store), '/detail');
    expect(opens('sozo://party/ABC', _store), '/watch-party');
    expect(opens('https://sozo.azamov.me/repo?url=x', _store), isNull);
  });

  testWidgets('pushing, going and restoring all pass the same gate', (
    tester,
  ) async {
    GoRouter routerAt(String start) => GoRouter(
      initialLocation: start,
      redirect: (_, state) => editionRedirect(_store, state.uri, state.extra),
      routes: [
        for (final path in ['/main', '/detail', '/torrents', '/unavailable'])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text(path)),
          ),
      ],
    );

    final router = routerAt('/main');
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text('/main'), findsOneWidget);

    unawaited(router.push('/torrents'));
    await tester.pumpAndSettle();
    expect(find.text('/unavailable'), findsOneWidget);

    router.pop();
    await tester.pumpAndSettle();
    unawaited(
      router.push(
        '/detail',
        extra: const DetailArgs(contentUrl: 'u', provider: 'cs:Films'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('/unavailable'), findsOneWidget);

    router.go('/detail', extra: const DetailArgs(contentUrl: 'u'));
    await tester.pumpAndSettle();
    expect(find.text('/detail'), findsOneWidget);

    final restored = routerAt('/torrents');
    await tester.pumpWidget(
      MaterialApp.router(key: UniqueKey(), routerConfig: restored),
    );
    await tester.pumpAndSettle();
    expect(find.text('/unavailable'), findsOneWidget);
  });
}
