// The search on the Settings page: from a word to the row itself.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/theme_controller.dart';
import 'package:soplay/features/app_lock/domain/repositories/app_lock_repository.dart';
import 'package:soplay/features/notifications/data/notification_prefs.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/profile/presentation/pages/player_settings_page.dart';
import 'package:soplay/features/profile/presentation/pages/settings_page.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/en.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _NoLock implements AppLockRepository {
  @override
  bool get isEnabled => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Notifications implements NotificationService {
  @override
  NotificationPrefs get prefs => const NotificationPrefs();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Session implements ProfileSession {
  @override
  bool get canManage => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  setUp(() async {
    await getIt.reset();
    for (final box in [AppConstants.settingsBox, AppConstants.authBox]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    final hive = HiveService();
    getIt
      ..registerSingleton<HiveService>(hive)
      ..registerSingleton<ThemeController>(ThemeController(hive))
      ..registerSingleton<AppLockRepository>(_NoLock())
      ..registerSingleton<NotificationService>(_Notifications())
      ..registerSingleton<ProfileSession>(_Session());
  });

  tearDown(() async {
    debugSetTvPlatform(false);
    await getIt.reset();
    await Hive.close();
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const SettingsPage()),
        GoRoute(
          path: '/player-settings',
          builder: (_, _) => const PlayerSettingsPage(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en')],
        startLocale: const Locale('en'),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => MaterialApp.router(
            routerConfig: router,
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a word finds a row far down another page and shows it', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Appearance'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'outline');
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsNothing);
    expect(find.text('Settings › Player'), findsWidgets);

    await tester.tap(find.text('Edge'));
    await tester.pumpAndSettle();
    expect(find.byType(PlayerSettingsPage), findsOneWidget);
    final row = tester.getRect(find.text('Edge'));
    expect(row.top, greaterThan(56));
    expect(row.bottom, lessThan(700));
  });

  testWidgets('a row on this page is shown in place', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'nsfw');
    await tester.pumpAndSettle();
    await tester.tap(find.text('18+ content'));
    await tester.pumpAndSettle();

    // The row itself with its switch, among its neighbours.
    expect(find.text('18+ content'), findsOneWidget);
    expect(find.byType(Switch), findsOneWidget);
    expect(find.text('Automation'), findsOneWidget);
  });

  testWidgets('says so when there is nothing, and clears back to the list', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'qqqq');
    await tester.pumpAndSettle();
    expect(find.text('No setting matches “qqqq”'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsOneWidget);
  });

  testWidgets('a remote passes the field without raising the keyboard', (
    tester,
  ) async {
    debugSetTvPlatform(true);
    await open(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Search settings'), findsOneWidget);

    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pumpAndSettle();
    }

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'default speed');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Default speed'), findsOneWidget);

    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.enter);
    expect(find.byType(PlayerSettingsPage), findsOneWidget);
  });
}
