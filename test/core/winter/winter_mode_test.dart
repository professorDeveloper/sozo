import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/glass/glass_power.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/theme/app_accent.dart';
import 'package:soplay/core/theme/app_palette.dart';
import 'package:soplay/core/theme/theme_controller.dart';
import 'package:soplay/core/winter/snowfall.dart';
import 'package:soplay/core/winter/winter_layer.dart';

Finder get _snow =>
    find.byWidgetPredicate((w) => w is CustomPaint && w.painter is SnowPainter);

Widget _app({bool enabled = true, bool still = false, Widget? child}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Snowfall(enabled: enabled, child: child ?? const SizedBox()),
      ),
    );

void main() {
  test('winter keeps lightness and black, and leaves the accent alone', () {
    for (final darkness in AppDarkness.values) {
      final plain = AppPalette.resolve(
        accent: AppAccent.fallback,
        darkness: darkness,
      );
      final winter = AppPalette.resolve(
        accent: AppAccent.fallback,
        darkness: darkness,
        winter: true,
      );
      expect(winter, isNot(plain));
      expect(winter.primary, plain.primary);
      for (final (a, b) in [
        (plain.background, winter.background),
        (plain.surface, winter.surface),
        (plain.card, winter.card),
        (plain.border, winter.border),
      ]) {
        expect(
          HSLColor.fromColor(b).lightness,
          closeTo(HSLColor.fromColor(a).lightness, 0.005),
        );
      }
    }
    expect(
      AppPalette.resolve(
        accent: AppAccent.fallback,
        darkness: AppDarkness.black,
        winter: true,
      ).background,
      const Color(0xFF000000),
    );
  });

  test('never over the player or the reader', () {
    expect(WinterLayer.snowsOn('/player'), isFalse);
    expect(WinterLayer.snowsOn('/reader'), isFalse);
    expect(WinterLayer.snowsOn('/main'), isTrue);
    expect(WinterLayer.snowsOn('/main', shorts: true), isFalse);
    expect(WinterLayer.snowsOn('/detail', shorts: true), isTrue);
  });

  testWidgets('snow falls and lets touches through', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      _app(
        child: GestureDetector(onTap: () => taps++, child: const Text('x')),
      ),
    );
    expect(_snow, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    final painter = tester.widget<CustomPaint>(_snow).painter! as SnowPainter;
    expect(painter.seconds.value, greaterThan(0.8));
    await tester.tapAt(const Offset(20, 20));
    expect(taps, 1);
  });

  testWidgets('it stops for Reduce Motion, weak phones and when off', (
    tester,
  ) async {
    await tester.pumpWidget(_app(still: true));
    expect(_snow, findsNothing);
    await tester.pumpWidget(_app(enabled: false));
    expect(_snow, findsNothing);
    await tester.pumpWidget(
      GlassPower.withReading(
        const GlassPowerReading(powerSave: true),
        child: _app(),
      ),
    );
    expect(_snow, findsNothing);
  });

  testWidgets('turning it on and off keeps the page below', (tester) async {
    const page = _Page();
    await tester.pumpWidget(_app(enabled: false, child: page));
    final before = tester.state(find.byType(_Page));
    await tester.pumpWidget(_app(child: page));
    expect(tester.state(find.byType(_Page)), same(before));
  });

  testWidgets('it stops in the background and comes back', (tester) async {
    await tester.pumpWidget(_app());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(_snow, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_snow, findsOneWidget);
  });

  testWidgets('the router can announce pages while the app is being built', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/main',
      routes: [
        for (final path in ['/main', '/player'])
          GoRoute(path: path, builder: (_, _) => Text(path)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => WinterLayer(
          theme: _Theme(),
          router: router,
          nav: NavController(),
          child: child!,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pump();
    expect(_snow, findsOneWidget);

    router.push('/player');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_snow, findsNothing);

    router.pop();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(_snow, findsOneWidget);
  });
}

class _Theme extends ChangeNotifier implements ThemeController {
  @override
  bool get isWinter => true;
  @override
  bool get hasSnow => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Page extends StatefulWidget {
  const _Page();
  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  @override
  Widget build(BuildContext context) => const Text('page');
}
