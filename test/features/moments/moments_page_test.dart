import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';
import 'package:soplay/features/moments/presentation/moments_page.dart';
import 'package:soplay/features/moments/presentation/title_moments.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/en.json').readAsStringSync())
          as Map<String, dynamic>;
}

Moment _moment(String id, String title, {int at = 2537000, int? episode}) =>
    Moment(
      id: id,
      contentUrl: '/$title',
      provider: 'vidapi',
      title: title,
      positionMs: at,
      durationMs: 6000000,
      episode: episode,
      savedAt: 1,
    );

void main() {
  late Directory dir;
  late MomentsService moments;
  final opened = <DetailArgs>[];

  setUp(() async {
    debugPhoneLayout = true;
    opened.clear();
    dir = Directory.systemTemp.createTempSync('sozo_moments_page_');
    Hive.init(dir.path);
    // In memory: a write to disk from under the test's clock never lands.
    for (final box in [
      AppConstants.settingsBox,
      AppConstants.privateFavoritesBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    moments = MomentsService(
      pictures: () async => Directory('${dir.path}/pictures'),
    );
    getIt
      ..registerSingleton<MomentsService>(moments)
      ..registerSingleton<PrivateListService>(PrivateListService());
  });
  tearDown(() async {
    debugPhoneLayout = false;
    await getIt.reset();
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget page, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => page),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add(state.extra! as DetailArgs);
            return const Scaffold(body: Text('the title'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.runAsync(() async {
      await EasyLocalization.ensureInitialized();
      await tester.pumpWidget(
        EasyLocalization(
          supportedLocales: const [Locale('en')],
          path: 'assets/translations',
          assetLoader: const _Translations(),
          child: Builder(
            builder: (context) => MaterialApp.router(
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              routerConfig: router,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
            ),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('a tap plays from the saved second', (tester) async {
    await tester.runAsync(() async {
      await moments.save(_moment('a', 'Charade'));
      await moments.save(_moment('b', 'Dark', episode: 4, at: 65000));
    });
    await pump(tester, const MomentsPage());
    expect(find.text('42:17'), findsOneWidget);
    expect(find.text('1:05'), findsOneWidget);
    await tester.tap(find.text('1:05'));
    await tester.pumpAndSettle();
    expect(opened.single.contentUrl, '/Dark');
    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.startEpisode, 4);
    expect(opened.single.startPositionMs, 65000);
  });

  testWidgets('a long press removes it, and an empty page says how to save '
      'one', (tester) async {
    await tester.runAsync(() => moments.save(_moment('a', 'Charade')));
    await pump(tester, const MomentsPage());
    await tester.longPress(find.text('42:17'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(moments.all(), isEmpty);
    expect(find.text('No saved moments yet'), findsOneWidget);
  });

  testWidgets('with very big text nothing runs over its card', (tester) async {
    await tester.runAsync(
      () =>
          moments.save(_moment('a', 'A very long title of a film', episode: 2)),
    );
    await pump(tester, const MomentsPage(), scale: 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the title page shows only its own, and nothing when there are '
      'none', (tester) async {
    await tester.runAsync(() async {
      await moments.save(_moment('a', 'Charade'));
      await moments.save(_moment('b', 'Dark', episode: 4));
    });
    final played = <String>[];
    await pump(
      tester,
      Scaffold(
        body: TitleMoments(
          urls: const {'/Dark'},
          onPlay: (m) => played.add(m.id),
        ),
      ),
      scale: 2,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Saved moments'), findsOneWidget);
    await tester.tap(find.text('42:17'));
    expect(played, ['b']);
    await tester.runAsync(() async {
      await moments.remove('b');
    });
    await tester.pumpAndSettle();
    expect(find.text('Saved moments'), findsNothing);
  });

  testWidgets('a film, which has no episode line, fits its row', (
    tester,
  ) async {
    await tester.runAsync(() => moments.save(_moment('a', 'Charade')));
    await pump(
      tester,
      Scaffold(
        body: TitleMoments(urls: const {'/Charade'}, onPlay: (_) {}),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('42:17'), findsOneWidget);
  });
}
