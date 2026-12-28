// The corner player as a phone has it, with a probe in place of PlayerPage
// (see player_dock_host_test.dart): the same State out and back, clear of the
// phone's edges, closed by throwing it off a side, and out of the way of
// sheets. PlayerDock.debugOnPhone stands in for the phone; nothing here has
// run on one.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/player/dock_floor.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/features/detail/domain/entities/player_args.dart';
import 'package:soplay/features/detail/presentation/pages/player_route.dart';
import 'package:soplay/features/detail/presentation/widgets/player_dock_host.dart';

final List<String> _events = [];

class _Probe extends StatefulWidget {
  const _Probe({super.key, required this.args});

  final PlayerArgs args;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  int ticks = 0;

  @override
  void initState() {
    super.initState();
    _events.add('init:${widget.args.title}');
  }

  @override
  void dispose() {
    _events.add('dispose:${widget.args.title}');
    super.dispose();
  }

  void dock() {
    PlayerDock.instance.dock(
      key: widget.key! as GlobalKey,
      args: widget.args,
      videoSize: const Size(1920, 1080),
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final dock = PlayerDock.instance;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: dock.expand,
      onPanStart: (_) => dock.dragStart(),
      onPanUpdate: (d) => dock.dragBy(d.delta),
      onPanEnd: (d) => dock.dragEnd(d.velocity.pixelsPerSecond),
      child: Text('probe ${widget.args.title} $ticks'),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home({this.bar = 0});

  final double bar;

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: Stack(
      children: [
        const Center(child: Text('home')),
        if (bar > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: DockFloor(child: SizedBox(height: bar)),
          ),
      ],
    ),
  );
}

PlayerArgs _args(String title) =>
    PlayerArgs(title: title, provider: 'test', headers: const {});

Widget _probe(GlobalKey key, PlayerArgs args) => _Probe(key: key, args: args);

const _phone = Size(393, 852);
const _gap = DockGeometry.phoneMargin;

final _navigator = GlobalKey<NavigatorState>();

Future<GoRouter> _pumpApp(
  WidgetTester tester, {
  double bar = 0,
  void Function(NavigationNotification)? onNavigation,
}) async {
  tester.view.physicalSize = _phone;
  tester.view.devicePixelRatio = 1;
  const insets = FakeViewPadding(top: 59, bottom: 34);
  tester.view.padding = insets;
  tester.view.viewPadding = insets;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    navigatorKey: _navigator,
    observers: [PlayerDock.popups],
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => _Home(bar: bar),
      ),
      GoRoute(path: '/other', builder: (_, _) => const Scaffold()),
      GoRoute(path: '/login', builder: (_, _) => const Scaffold()),
      GoRoute(
        path: '/player',
        builder: (_, state) =>
            PlayerRoute(args: state.extra! as PlayerArgs, pageBuilder: _probe),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      builder: (context, child) =>
          // Between the host and WidgetsApp, which hears it last.
          NotificationListener<NavigationNotification>(
            onNotification: (n) {
              onNavigation?.call(n);
              return false;
            },
            child: PlayerDockHost(
              router: router,
              pageBuilder: _probe,
              child: child!,
            ),
          ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

Finder get _frame => find.byKey(PlayerDockHost.frameKey);

_ProbeState _state(WidgetTester tester) =>
    tester.state<_ProbeState>(find.byType(_Probe));

String _path(GoRouter router) =>
    router.routerDelegate.currentConfiguration.last.matchedLocation;

Future<void> _openAndDock(WidgetTester tester, GoRouter router) async {
  unawaited(router.push('/player', extra: _args('A')));
  await tester.pumpAndSettle();
  final s = _state(tester);
  // ignore: invalid_use_of_protected_member
  s.setState(() => s.ticks = 3);
  s.dock();
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  setUp(() {
    _events.clear();
    PlayerDock.instance.debugReset();
    PlayerDock.debugOnPhone = true;
  });
  tearDown(PlayerDock.instance.debugReset);

  testWidgets('docks and opens again with the same State', (tester) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    expect(_path(router), '/');
    expect(_events, ['init:A']);
    expect(find.text('probe A 3'), findsOneWidget);

    await tester.tapAt(tester.getCenter(_frame));
    await tester.pumpAndSettle();
    expect(_path(router), '/player');
    expect(_frame, findsNothing);
    expect(_events, ['init:A']);
    expect(find.text('probe A 3'), findsOneWidget);
  });

  testWidgets('rests above the home indicator, and above the tab bar', (
    tester,
  ) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    final rect = tester.getRect(_frame);
    expect(rect.bottom, _phone.height - 34 - _gap);
    expect(rect.right, _phone.width - _gap);
    expect(rect.width / _phone.width, inInclusiveRange(0.55, 0.60));
  });

  testWidgets('a tab bar measured by DockFloor lifts it', (tester) async {
    final router = await _pumpApp(tester, bar: 96);
    await _openAndDock(tester, router);
    expect(tester.getRect(_frame).bottom, _phone.height - 96 - _gap);
    // The floor stays on a page without the bar, so it does not jump.
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    expect(tester.getRect(_frame).bottom, _phone.height - 96 - _gap);
  });

  testWidgets('the keyboard pushes it up and lets it down', (tester) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    final rest = tester.getRect(_frame);
    tester.view.viewInsets = const FakeViewPadding(bottom: 336);
    await tester.pumpAndSettle();
    expect(tester.getRect(_frame).bottom, _phone.height - 336 - _gap);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(tester.getRect(_frame), rest);
    expect(_events, ['init:A']);
  });

  testWidgets('a drag up and across leaves it in the other corner', (
    tester,
  ) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    final gesture = await tester.startGesture(tester.getCenter(_frame));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-20, -70));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(PlayerDock.instance.corner, DockCorner.topLeft);
    expect(tester.getRect(_frame).topLeft, const Offset(_gap, 59 + _gap));
    expect(_events, ['init:A']);
  });

  testWidgets('a flick off the side slides it out, then closes it', (
    tester,
  ) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    await tester.fling(_frame, const Offset(120, 0), 1500);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Still playing while it is on its way out.
    expect(_events, ['init:A']);
    await tester.pumpAndSettle();
    expect(_frame, findsNothing);
    expect(_events, ['init:A', 'dispose:A']);
    expect(PlayerDock.instance.isDocked, isFalse);

    // The next one starts in its corner, not on the way out.
    await _openAndDock(tester, router);
    expect(tester.getRect(_frame).right, _phone.width - _gap);
  });

  testWidgets('no resize grips', (tester) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    final before = tester.getRect(_frame);
    final gesture = await tester.startGesture(
      Offset(before.left + 2, before.center.dy),
    );
    await gesture.moveBy(const Offset(-30, 0));
    await gesture.moveBy(const Offset(-30, 0));
    await tester.pump(const Duration(milliseconds: 300));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(_frame).size, before.size);
  });

  testWidgets('a sheet covers it, and it plays on under it', (tester) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    double opacity() => tester
        .widget<AnimatedOpacity>(
          find.ancestor(of: _frame, matching: find.byType(AnimatedOpacity)),
        )
        .opacity;
    expect(opacity(), 1);

    unawaited(
      showModalBottomSheet<void>(
        context: _navigator.currentContext!,
        builder: (_) => const SizedBox(
          height: 300,
          width: double.infinity,
          child: Text('sheet'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(opacity(), 0);
    expect(_events, ['init:A']);
    // A tap where it stood reaches the sheet, not the player.
    await tester.tapAt(const Offset(300, 760));
    await tester.pumpAndSettle();
    expect(_path(router), '/');
    expect(find.text('sheet'), findsOneWidget);

    _navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(opacity(), 1);
    expect(_events, ['init:A']);
  });

  testWidgets('it does not tell Android there is nothing to go back to', (
    tester,
  ) async {
    final canPop = <bool>[];
    final router = await _pumpApp(
      tester,
      onNavigation: (n) => canPop.add(n.canHandlePop),
    );
    unawaited(router.push('/other'));
    await tester.pumpAndSettle();
    await _openAndDock(tester, router);
    expect(_path(router), '/other');
    expect(canPop.last, isTrue);

    // Something the docked page opens and closes in its own Navigator, with
    // no page change of the app's after it to put the answer right.
    canPop.clear();
    final inner = Navigator.of(tester.element(find.byType(_Probe)));
    unawaited(
      inner.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const Text('x')),
      ),
    );
    await tester.pumpAndSettle();
    inner.pop();
    await tester.pumpAndSettle();
    expect(canPop, isNot(contains(false)));
  });

  testWidgets('another title, and signing out, close it', (tester) async {
    final router = await _pumpApp(tester);
    await _openAndDock(tester, router);
    unawaited(router.push('/player', extra: _args('B')));
    await tester.pumpAndSettle();
    expect(_events, ['init:A', 'dispose:A', 'init:B']);
    _state(tester).dock();
    await tester.pumpAndSettle();
    router.go('/login');
    await tester.pumpAndSettle();
    expect(_frame, findsNothing);
    expect(_events.last, 'dispose:B');
  });
}
