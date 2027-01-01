// No push reaches an iPhone. What is promised there, asked for and offered has
// to be what the app can do by itself.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/anilist/data/airing_reminders.dart';
import 'package:soplay/features/notifications/data/notification_prefs.dart';
import 'package:soplay/features/notifications/data/priming_cooldown.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/notifications/domain/repositories/notifications_repository.dart';
import 'package:soplay/features/notifications/presentation/pages/notification_settings_page.dart';
import 'package:soplay/features/notifications/presentation/widgets/notification_priming.dart';
import 'package:soplay/features/tracker/data/library_update_scheduler.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';
import 'package:soplay/features/tracker/presentation/widgets/follow_bell.dart';

class _Repository implements NotificationsRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Reminders implements AiringReminders {
  @override
  bool get enabled => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Scheduler implements LibraryUpdateScheduler {
  @override
  int get intervalHours => 6;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// The system, as the plugins see it.
class _Phone {
  var allowed = false;
  var prompts = 0;
  final opened = <String>[];

  void plugIn() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('dexterous.com/flutter/local_notifications'),
      (call) async => switch (call.method) {
        'initialize' => true,
        'checkPermissions' => {
          'isEnabled': allowed,
          'isAlertEnabled': allowed,
          'isBadgeEnabled': allowed,
          'isSoundEnabled': allowed,
          'isProvisionalEnabled': false,
          'isCriticalEnabled': false,
        },
        'requestPermissions' => () {
          prompts++;
          return allowed;
        }(),
        _ => null,
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        if (call.method == 'launch') opened.add('${call.arguments['url']}');
        return true;
      },
    );
  }
}

FollowedTitle _followed(String provider) => FollowedTitle(
  contentUrl: 'https://site/x',
  provider: provider,
  title: 'T',
  thumbnail: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Phone phone;
  late NotificationService service;
  late PrimingCooldown cooldown;

  setUpAll(
    () => Localization.load(
      const Locale('en'),
      translations: Translations(
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    ),
  );

  setUp(() async {
    await getIt.reset();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final box = await Hive.openBox('iphone', bytes: Uint8List(0));
    phone = _Phone()..plugIn();
    service = NotificationService(
      repository: _Repository(),
      prefs: NotificationPrefsStore(box: box),
      cooldown: cooldown = PrimingCooldown(box: box),
    );
    getIt
      ..registerSingleton<NotificationService>(service)
      ..registerSingleton<AiringReminders>(_Reminders())
      ..registerSingleton<LibraryUpdateScheduler>(_Scheduler());
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await getIt.reset();
    await Hive.close();
  });

  Future<void> on(
    TargetPlatform platform,
    WidgetTester tester,
    Widget page,
    Future<void> Function() body,
  ) async {
    await tester.runAsync(service.ensureInitialized);
    debugDefaultTargetPlatformOverride = platform;
    tester.view
      ..physicalSize = const Size(390, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pumpAndSettle();
    await body();
    debugDefaultTargetPlatformOverride = null;
  }

  test('one refusal is final, and Settings is where it is undone', () async {
    expect(await service.permanentlyDenied, isFalse, reason: 'not asked yet');
    expect(await service.requestPermission(), isFalse);
    expect(await service.permanentlyDenied, isTrue);

    expect(await service.openSystemSettings(), isTrue);
    expect(phone.opened, ['app-settings:']);

    phone.allowed = true;
    expect(await service.permanentlyDenied, isFalse);
  });

  testWidgets('"Turn on" after a refusal opens Settings', (tester) async {
    await tester.runAsync(cooldown.markSystemPromptShown);
    await on(
      TargetPlatform.iOS,
      tester,
      const NotificationSettingsPage(),
      () async {
        await tester.tap(
          find.text('release_notify.priming_open_settings'.tr()).first,
        );
        await tester.pumpAndSettle();
        expect(phone.opened, ['app-settings:']);
        expect(phone.prompts, 0);
      },
    );
  });

  testWidgets('no switch for what only a push can bring', (tester) async {
    final pushed = [
      for (final k in ['friends', 'streak', 'announcements'])
        'release_notify.type_$k'.tr(),
    ];
    await on(
      TargetPlatform.iOS,
      tester,
      const NotificationSettingsPage(),
      () async {
        for (final name in pushed) {
          expect(find.text(name), findsNothing, reason: name);
        }
        expect(find.text('release_notify.type_releases'.tr()), findsOneWidget);
        expect(find.text('release_notify.type_airing'.tr()), findsOneWidget);
        expect(find.text('release_notify.ios_check_note'.tr()), findsOneWidget);
      },
    );
  });

  testWidgets('Android keeps them all', (tester) async {
    await on(
      TargetPlatform.android,
      tester,
      const NotificationSettingsPage(),
      () async {
        for (final k in ['friends', 'streak', 'announcements']) {
          expect(find.text('release_notify.type_$k'.tr()), findsOneWidget);
        }
        expect(find.text('release_notify.ios_check_note'.tr()), findsNothing);
      },
    );
  });

  testWidgets('the request says what will come, and only that', (tester) async {
    await on(
      TargetPlatform.iOS,
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showNotificationPriming(context, titleHint: 'T'),
            child: const Text('follow'),
          ),
        ),
      ),
      () async {
        await tester.tap(find.text('follow'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(
          find.text('release_notify.ios_body_title'.tr(args: ['T'])),
          findsOneWidget,
        );
        expect(
          find.text('release_notify.priming_body_title'.tr(args: ['T'])),
          findsNothing,
        );
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      },
    );
  });

  test('a catalogue title has nobody to announce it', () {
    expect(canAnnounce(_followed('cat:tmdb')), isFalse);
    expect(canAnnounce(_followed('animego')), isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(canAnnounce(_followed('cat:tmdb')), isTrue);
  });
}
