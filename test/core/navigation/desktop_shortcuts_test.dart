// The computer's keys for the whole app: what each does, and where they are
// silent.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/desktop_shortcuts.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/navigation/shortcuts_panel.dart';
import 'package:soplay/core/storage/hive_service.dart';

import '../../support/desktop_app.dart';

class _Hive implements HiveService {
  @override
  int getDoubleTapSeekSeconds() => 15;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

const _tabs = [TabId.home, TabId.search, TabId.myList, TabId.profile];

void main() {
  late NavController nav;
  late GoRouter router;
  late ValueNotifier<bool> popups;
  late bool locked;
  late int refreshed;
  late int homes;
  late ScrollController scroll;
  final field = GlobalKey();

  setUpAll(() async {
    await prepareTranslations();
    await loadRealFonts();
  });

  Future<void> pump(WidgetTester tester, {String language = 'en'}) async {
    setWindow(tester, const Size(1366, 768));
    nav = NavController()
      ..tabIndexResolver = _tabs.indexOf
      ..tabCounter = (() => _tabs.length);
    getIt
      ..registerSingleton<NavController>(nav)
      ..registerSingleton<HiveService>(_Hive());
    addTearDown(getIt.reset);
    popups = ValueNotifier(false);
    locked = false;
    refreshed = 0;
    homes = 0;
    scroll = ScrollController();
    GoRoute page(String path, {Widget? child}) => GoRoute(
      path: path,
      pageBuilder: (_, _) =>
          NoTransitionPage(child: Scaffold(body: child ?? Text(path))),
    );
    router = GoRouter(
      initialLocation: '/main',
      routes: [
        page(
          '/main',
          child: _Home(
            onMade: () => homes++,
            child: Column(
              children: [
                TextField(key: field),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async => refreshed++,
                    child: ListView.builder(
                      controller: scroll,
                      itemExtent: 100,
                      itemCount: 100,
                      itemBuilder: (_, i) => Text('row $i'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        page('/detail'),
        page('/player'),
        page('/reader'),
        page('/settings'),
        page('/splash'),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      desktopApp(
        language: language,
        router: router,
        builder: (context, child) => DesktopShortcuts(
          router: router,
          nav: nav,
          popupOpen: popups,
          isLocked: () => locked,
          child: child!,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(
    WidgetTester tester,
    LogicalKeyboardKey key, {
    LogicalKeyboardKey? held,
    String? character,
  }) async {
    if (held != null) await tester.sendKeyDownEvent(held);
    await tester.sendKeyEvent(key, character: character);
    if (held != null) await tester.sendKeyUpEvent(held);
    await tester.pumpAndSettle();
  }

  /// Ctrl and the key at [place], which writes [letter] on this keyboard. The
  /// simulated Android keyboard has no such letters, a Windows one does.
  Future<void> pressAt(
    WidgetTester tester,
    PhysicalKeyboardKey place,
    String letter,
  ) async {
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    final event = KeyDownEvent(
      physicalKey: place,
      logicalKey: LogicalKeyboardKey(letter.codeUnitAt(0)),
      timeStamp: Duration.zero,
    );
    final shortcuts = tester.widget<Focus>(
      find
          .descendant(
            of: find.byType(DesktopShortcuts),
            matching: find.byType(Focus),
          )
          .first,
    );
    shortcuts.onKeyEvent!(FocusNode(), event);
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.controlLeft,
      platform: 'windows',
    );
    await tester.pumpAndSettle();
  }

  const ctrl = LogicalKeyboardKey.controlLeft;
  String place() =>
      router.routerDelegate.currentConfiguration.matches.last.matchedLocation;

  bool asksForSearch() {
    final asks =
        nav.index.value == _tabs.indexOf(TabId.search) && nav.searchCaret.value;
    nav
      ..searchCaret.value = false
      ..goTo(0);
    return asks;
  }

  testWidgets('Ctrl+K, Ctrl+F and / open search with the caret in the field', (
    tester,
  ) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    expect(asksForSearch(), isTrue);
    await press(tester, LogicalKeyboardKey.keyF, held: ctrl);
    expect(asksForSearch(), isTrue);
    await press(tester, LogicalKeyboardKey.slash, character: '/');
    expect(asksForSearch(), isTrue);
    await press(tester, LogicalKeyboardKey.keyK, character: 'k');
    expect(asksForSearch(), isFalse, reason: 'a bare letter is nobody\'s key');
  });

  testWidgets('Ctrl+K is found by its place on a Russian keyboard', (
    tester,
  ) async {
    await pump(tester);
    await pressAt(tester, PhysicalKeyboardKey.keyK, 'л');
    expect(asksForSearch(), isTrue);
  });

  testWidgets('from a title, search closes the title and keeps the tabs', (
    tester,
  ) async {
    await pump(tester);
    router.push('/detail');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    expect(place(), '/main');
    expect(asksForSearch(), isTrue);
    expect(homes, 1, reason: 'the tabs under it were not built again');
  });

  testWidgets('Ctrl and a digit open that tab, if there is one', (
    tester,
  ) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.digit3, held: ctrl);
    expect(nav.index.value, 2);
    await press(tester, LogicalKeyboardKey.digit9, held: ctrl);
    expect(nav.index.value, 2);
    await press(tester, LogicalKeyboardKey.digit1, character: '1');
    expect(nav.index.value, 2, reason: 'a digit alone does nothing');
    // What a French keyboard writes with this key.
    await pressAt(tester, PhysicalKeyboardKey.digit1, '&');
    expect(nav.index.value, 0);
  });

  testWidgets('Alt+Left goes back, Ctrl+comma opens settings once', (
    tester,
  ) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.comma, held: ctrl);
    await press(tester, LogicalKeyboardKey.comma, held: ctrl);
    expect(place(), '/settings');
    await press(
      tester,
      LogicalKeyboardKey.arrowLeft,
      held: LogicalKeyboardKey.altLeft,
    );
    expect(place(), '/main');
    await press(
      tester,
      LogicalKeyboardKey.arrowLeft,
      held: LogicalKeyboardKey.altLeft,
    );
    expect(place(), '/main');
  });

  testWidgets('F5 and Ctrl+R refresh the page in front', (tester) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.f5);
    expect(refreshed, 1);
    await press(tester, LogicalKeyboardKey.keyR, held: ctrl);
    expect(refreshed, 2);
    router.push('/detail');
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.f5);
    expect(refreshed, 2, reason: 'not the page that is covered');
  });

  testWidgets('the page scrolls with the keys of a browser', (tester) async {
    await pump(tester);
    await press(tester, LogicalKeyboardKey.pageDown);
    expect(scroll.offset, greaterThan(400));
    await press(tester, LogicalKeyboardKey.pageUp);
    expect(scroll.offset, 0);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(scroll.offset, 90);
    await press(tester, LogicalKeyboardKey.end);
    expect(scroll.offset, scroll.position.maxScrollExtent);
    await press(tester, LogicalKeyboardKey.home);
    expect(scroll.offset, 0);
  });

  testWidgets('? shows the keys, with the step the viewer chose', (
    tester,
  ) async {
    await pump(tester);
    await press(
      tester,
      LogicalKeyboardKey.slash,
      held: LogicalKeyboardKey.shiftLeft,
      character: '?',
    );
    expect(find.byType(ShortcutsPanel), findsOneWidget);
    expect(find.text('Seek back / forward 15s'), findsOneWidget);
    expect(find.text('Jump back / forward 45s'), findsOneWidget);
    expect(find.text('Ctrl 1 – 4'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.byType(ShortcutsPanel), findsNothing);
    expect(place(), '/main');
  });

  testWidgets('while typing only the keys with a modifier are heard', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(field));
    await tester.pump();
    await press(tester, LogicalKeyboardKey.slash, character: '/');
    expect(asksForSearch(), isFalse);
    await press(tester, LogicalKeyboardKey.slash, character: '?');
    expect(find.byType(ShortcutsPanel), findsNothing);
    await press(tester, LogicalKeyboardKey.end);
    await press(tester, LogicalKeyboardKey.pageDown);
    expect(scroll.offset, 0);
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    expect(asksForSearch(), isTrue);
  });

  for (final path in const ['/player', '/reader', '/splash']) {
    testWidgets('silent on $path', (tester) async {
      await pump(tester);
      path == '/splash' ? router.go(path) : router.push(path);
      await tester.pumpAndSettle();
      await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
      await press(tester, LogicalKeyboardKey.slash, character: '/');
      await press(tester, LogicalKeyboardKey.digit3, held: ctrl);
      await press(tester, LogicalKeyboardKey.slash, character: '?');
      expect(place(), path);
      expect(nav.index.value, 0);
      expect(nav.searchCaret.value, isFalse);
      expect(find.byType(ShortcutsPanel), findsNothing);
    });
  }

  testWidgets('silent behind a dialog, and while the app is locked', (
    tester,
  ) async {
    await pump(tester);
    popups.value = true;
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    await press(tester, LogicalKeyboardKey.f5);
    expect(asksForSearch(), isFalse);
    expect(refreshed, 0);

    popups.value = false;
    router.push('/detail');
    await tester.pumpAndSettle();
    locked = true;
    await press(tester, LogicalKeyboardKey.escape);
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    expect(place(), '/detail');
  });

  testWidgets('a Mac holds Cmd, and Ctrl is left alone', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await pump(tester);
    await press(tester, LogicalKeyboardKey.keyK, held: ctrl);
    expect(asksForSearch(), isFalse);
    await press(
      tester,
      LogicalKeyboardKey.keyK,
      held: LogicalKeyboardKey.metaLeft,
    );
    expect(asksForSearch(), isTrue);
    router.push('/detail');
    await tester.pumpAndSettle();
    await press(
      tester,
      LogicalKeyboardKey.bracketLeft,
      held: LogicalKeyboardKey.metaLeft,
    );
    expect(place(), '/main');
    debugDefaultTargetPlatformOverride = null;
  });

  for (final language in const ['en', 'ru', 'uz', 'de', 'ar', 'ku']) {
    for (final size in const [Size(1366, 768), Size(800, 560)]) {
      testWidgets('the panel fits $size in $language', (tester) async {
        await pump(tester, language: language);
        setWindow(tester, size);
        await press(tester, LogicalKeyboardKey.slash, character: '?');
        expect(find.byType(ShortcutsPanel), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _Home extends StatefulWidget {
  const _Home({required this.onMade, required this.child});
  final VoidCallback onMade;
  final Widget child;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  @override
  void initState() {
    super.initState();
    widget.onMade();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
