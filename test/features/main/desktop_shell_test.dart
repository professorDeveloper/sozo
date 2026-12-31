// The computer's shell: tabs built when they are first opened, the menu beside
// the page, and pages told how wide they really are.
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/nav_prefs.dart';
import 'package:soplay/features/main/presentation/pages/main_page.dart';
import 'package:soplay/features/main/presentation/widgets/desktop_side_nav.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';

import '../../support/desktop_app.dart';

class _Hive implements HiveService {
  _Hive({this.desktopNavStyle = 'side'});

  @override
  final String desktopNavStyle;
  @override
  final ValueNotifier<String> currentProviderChanged = ValueNotifier('');
  @override
  String get navStyle => 'solid';
  @override
  bool get compactNavOnScroll => true;
  @override
  List<String> get tabOrder => encodeTabOrder(kDefaultTabs);
  @override
  bool get hasSeenShortsRefreshShowcase => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Providers extends Cubit<ProviderState> implements ProviderBloc {
  _Providers() : super(ProviderInitial());
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late List<TabId> made;
  late Map<TabId, double> widths;
  late Map<TabId, bool> ticking;

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    _Hive? hive,
    String language = 'en',
  }) async {
    made = [];
    widths = {};
    ticking = {};
    setWindow(tester, size);
    getIt
      ..registerSingleton<HiveService>(hive ?? _Hive())
      ..registerSingleton<NavController>(NavController());
    addTearDown(getIt.reset);
    MainPage.debugTabs = (id) =>
        (_) => _Tab(
          id: id,
          onMade: () => made.add(id),
          onBuild: (context) {
            widths[id] = MediaQuery.sizeOf(context).width;
            ticking[id] = TickerMode.valuesOf(context).enabled;
          },
        );
    addTearDown(() => MainPage.debugTabs = null);
    await tester.pumpWidget(
      BlocProvider<ProviderBloc>(
        create: (_) => _Providers(),
        child: desktopApp(home: const MainPage(), language: language),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUpAll(() async {
    await prepareTranslations();
    await loadRealFonts();
  });

  testWidgets('a tab is built when it is first opened, and kept', (
    tester,
  ) async {
    await pump(tester, const Size(1366, 768));
    expect(made, [TabId.home]);

    getIt<NavController>().goToId(TabId.search);
    await tester.pump();
    expect(made, [TabId.home, TabId.search]);
    expect(ticking[TabId.home], isFalse, reason: 'hidden pages rest');

    getIt<NavController>().goToId(TabId.home);
    await tester.pump();
    expect(made, [TabId.home, TabId.search]);
    expect(ticking[TabId.home], isTrue);
  });

  testWidgets('neither the window edge nor the setting re-mounts a page', (
    tester,
  ) async {
    await pump(tester, const Size(1366, 768));
    tester.view.physicalSize = const Size(820, 600);
    await tester.pump();
    NavPrefs.desktopStyle.value = NavPrefs.floating;
    await tester.pump();
    expect(find.byType(DesktopSideNav), findsNothing);
    expect(widths[TabId.home], 820);
    expect(made, [TabId.home]);
  });

  for (final width in const [800.0, 1000.0, 1366.0, 1920.0, 2560.0]) {
    testWidgets('the menu stands beside the page at $width, names visible', (
      tester,
    ) async {
      await pump(tester, Size(width, 720));
      expect(widths[TabId.home], width - DesktopSideNav.width);
      final page = tester.getRect(find.byType(_Tab));
      final menu = tester.getRect(find.byType(DesktopSideNav));
      expect(menu.overlaps(page), isFalse);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('My List'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final language in const ['uz', 'ru', 'de', 'ar', 'ku']) {
    testWidgets('no name in the menu is cut in $language', (tester) async {
      await pump(tester, const Size(1366, 768), language: language);
      expect(tester.takeException(), isNull);
      for (final text in tester.renderObjectList<RenderParagraph>(
        find.descendant(
          of: find.byType(DesktopSideNav),
          matching: find.byType(RichText),
        ),
      )) {
        expect(text.didExceedMaxLines, isFalse, reason: '${text.text}');
      }
    });
  }

  testWidgets('the floating bar stays for whoever chose it', (tester) async {
    await pump(
      tester,
      const Size(1366, 768),
      hive: _Hive(desktopNavStyle: 'floating'),
    );
    expect(find.byType(DesktopSideNav), findsNothing);
    expect(widths[TabId.home], 1366);
  });

  testWidgets('click, Enter and Space open a tab', (tester) async {
    await pump(tester, const Size(1366, 768));
    final nav = getIt<NavController>();
    await tester.tap(find.text('My List'), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(nav.isActive(TabId.myList), isTrue);

    for (final key in [LogicalKeyboardKey.enter, LogicalKeyboardKey.space]) {
      nav.goToId(TabId.home);
      await tester.pump();
      Focus.of(tester.element(find.text('Search'))).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(key);
      await tester.pump();
      expect(nav.isActive(TabId.search), isTrue, reason: '$key');
    }
  });
}

class _Tab extends StatefulWidget {
  const _Tab({required this.id, required this.onMade, required this.onBuild});

  final TabId id;
  final VoidCallback onMade;
  final ValueChanged<BuildContext> onBuild;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  @override
  void initState() {
    super.initState();
    widget.onMade();
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuild(context);
    return const SizedBox.expand();
  }
}
