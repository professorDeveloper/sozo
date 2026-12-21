// No translations are loaded, so every label is its own key.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';
import 'package:soplay/features/detail/presentation/widgets/external_links_sheet.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/presentation/pages/stremio_addons_page.dart';

import 'stremio_fakes.dart';

void main() {
  late FakeAddons web;
  late StremioAddonStore store;

  setUp(() async {
    await getIt.reset();
    web = FakeAddons();
    store = StremioAddonStore(box: () => null);
    final client = fakeClient(web);
    getIt
      ..registerSingleton(store)
      ..registerSingleton<StremioClient>(client)
      ..registerSingleton(
        StremioBridge(client: client, store: store, label: (k) => k),
      );
  });
  tearDown(() => getIt.reset());

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: StremioAddonsPage()));
    await tester.pump();
  }

  /// Real requests finish outside the fake clock.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> check(WidgetTester tester, String link) async {
    await tester.enterText(find.byType(TextField), link);
    await tester.tap(find.text('stremio.check'));
    await settle(tester);
  }

  testWidgets('empty, it explains itself and offers the recommended ones', (
    tester,
  ) async {
    await open(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('stremio.empty_title'), findsOneWidget);
    expect(find.text('Cinemeta'), findsOneWidget);
    expect(find.text('stremio.about_opensubtitles'), findsOneWidget);
  });

  testWidgets('a wrong link is explained and nothing is asked', (tester) async {
    await open(tester);
    await check(tester, 'http://films.example/manifest.json');
    expect(find.text('stremio.error_insecure'), findsOneWidget);
    expect(web.requests, isEmpty);
    await check(tester, 'https://films.example/manifest.json');
    expect(find.text('stremio.error_not_addon'), findsOneWidget);
    expect(store.addons(), isEmpty);
  });

  testWidgets('shows what an addon offers, and adds it only when told', (
    tester,
  ) async {
    web.routes['films.example/manifest.json'] = manifestJson(
      catalogs: [catalogJson('movie', 'top')],
    );
    await open(tester);
    await check(tester, 'stremio://films.example/manifest.json');
    expect(find.text('Films'), findsOneWidget);
    expect(find.text('v1.2.0 · films.example'), findsOneWidget);
    expect(find.text('stremio.offers_catalogues'), findsOneWidget);
    expect(find.text('stremio.offers_streams'), findsOneWidget);
    expect(find.text('stremio.offers_subtitles'), findsNothing);
    expect(store.addons(), isEmpty);

    await tester.tap(find.text('stremio.add'));
    await settle(tester);
    expect(store.addons().single.providerId, 'st:org.films');
    expect(find.text('stremio.added'), findsOneWidget);
    expect(find.text('stremio.empty_title'), findsNothing);
  });

  testWidgets('one that needs settings cannot be added as it is', (
    tester,
  ) async {
    web.routes['films.example/manifest.json'] = manifestJson(
      hints: {'configurable': true, 'configurationRequired': true},
    );
    await open(tester);
    await check(tester, 'films.example');
    expect(find.text('stremio.configure_required'), findsOneWidget);
    expect(find.text('stremio.open_settings'), findsOneWidget);
    expect(find.text('stremio.add'), findsNothing);
  });

  testWidgets('an 18+ one is refused while 18+ is off', (tester) async {
    web.routes['films.example/manifest.json'] = manifestJson(
      hints: {'adult': true},
    );
    await open(tester);
    await check(tester, 'films.example');
    expect(find.text('stremio.adult_off'), findsOneWidget);
    expect(find.text('stremio.add'), findsNothing);
  });

  testWidgets('switch, order and remove', (tester) async {
    for (final id in ['One', 'Two']) {
      final a = addonAt(
        'https://$id.example/manifest.json',
        manifestJson(id: id, name: id),
      );
      await store.add(a.manifestUrl, a.manifest);
    }
    await open(tester);
    expect(find.text('stremio.footnote_order'), findsOneWidget);

    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(store.byId('One')!.enabled, isFalse);

    Future<void> menu(int row, String item) async {
      await tester.tap(find.byIcon(Icons.more_vert_rounded).at(row));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('stremio.move_up'), findsNothing);
    expect(find.text('stremio.open_settings'), findsNothing);
    await tester.tap(find.text('stremio.move_down'));
    await tester.pumpAndSettle();
    expect([for (final a in store.addons()) a.id], ['Two', 'One']);

    await menu(0, 'stremio.remove');
    await tester.tap(find.text('general.cancel'));
    await tester.pumpAndSettle();
    expect(store.addons(), hasLength(2));
    await menu(0, 'stremio.remove');
    await tester.tap(find.text('general.remove'));
    await tester.pumpAndSettle();
    expect([for (final a in store.addons()) a.id], ['One']);
  });

  testWidgets('reload takes the new manifest and says when it cannot', (
    tester,
  ) async {
    final a = addonAt('https://films.example/manifest.json', manifestJson());
    await store.add(a.manifestUrl, a.manifest);
    web.routes['films.example/manifest.json'] = manifestJson(name: 'Films 2');
    await open(tester);
    Future<void> reload() async {
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('stremio.reload'));
      await settle(tester);
    }

    await reload();
    expect(find.text('Films 2'), findsOneWidget);
    expect(find.text('stremio.updated'), findsOneWidget);
    web.routes['films.example/manifest.json'] = 500;
    await reload();
    expect(find.text('stremio.error_server (500)'), findsOneWidget);
    expect(find.text('Films 2'), findsOneWidget);
  });

  testWidgets('a long text in a narrow, enlarged window still fits', (
    tester,
  ) async {
    final a = addonAt(
      'https://films.example/manifest.json',
      manifestJson(name: 'A very long addon name that goes on and on'),
    );
    await store.add(a.manifestUrl, a.manifest);
    tester.view.physicalSize = const Size(320, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const StremioAddonsPage(),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('places outside the app are listed, with a way back', (
    tester,
  ) async {
    var other = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showExternalLinksSheet(
              context,
              found: const ExternalLinksException('Only elsewhere', [
                ExternalLink(label: 'Shop', url: 'https://shop.example/1'),
              ]),
              onFindOther: () => other++,
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Only elsewhere'), findsOneWidget);
    expect(find.text('Shop'), findsOneWidget);
    await tester.tap(find.text('player.alt_sources'));
    await tester.pumpAndSettle();
    expect(other, 1);
    expect(find.text('Shop'), findsNothing);
  });
}
