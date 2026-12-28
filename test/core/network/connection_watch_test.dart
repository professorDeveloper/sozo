// "No internet" and "Back online": said about states that last, not about
// every report the system makes.
import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/network/connection_watch.dart';
import 'package:soplay/core/widgets/connection_pill.dart';

const _none = [ConnectivityResult.none];
const _wifi = [ConnectivityResult.wifi];

const _drop = Duration(milliseconds: 2600);
const _return = Duration(milliseconds: 1100);

void main() {
  late StreamController<List<ConnectivityResult>> changes;
  late List<ConnectivityResult> now;
  late ConnectionWatch watch;
  late List<ConnectionNotice> said;

  ConnectionWatch start() {
    watch = ConnectionWatch(changes: changes.stream, check: () async => now);
    watch.addListener(() => said.add(watch.value));
    return watch;
  }

  void report(List<ConnectivityResult> kinds) {
    now = kinds;
    changes.add(kinds);
  }

  setUp(() {
    changes = StreamController.broadcast();
    now = _wifi;
    said = [];
  });

  tearDown(() => changes.close());

  group('what is said', () {
    testWidgets('a drop that lasts, and the way back', (tester) async {
      start();
      await tester.pump();
      report(_none);
      await tester.pump(const Duration(seconds: 2));
      expect(said, isEmpty);
      await tester.pump(const Duration(seconds: 1));
      expect(said, [ConnectionNotice.offline]);

      report(_wifi);
      await tester.pump(_return);
      expect(watch.value, ConnectionNotice.back);
      await tester.pump(const Duration(seconds: 3));
      expect(watch.value, ConnectionNotice.none);
      watch.dispose();
    });

    testWidgets('nothing about a short drop, however often', (tester) async {
      start();
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        report(_none);
        await tester.pump(const Duration(seconds: 1));
        report([ConnectivityResult.mobile]);
        await tester.pump(const Duration(milliseconds: 300));
      }
      await tester.pump(const Duration(seconds: 10));
      expect(said, isEmpty);
      watch.dispose();
    });

    testWidgets('repeated reports do not put it off', (tester) async {
      start();
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        report(_none);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(said, [ConnectionNotice.offline]);
      watch.dispose();
    });

    testWidgets('a return that does not hold is not called back', (
      tester,
    ) async {
      start();
      await tester.pump();
      report(_none);
      await tester.pump(_drop);
      report(_wifi);
      await tester.pump(const Duration(milliseconds: 500));
      report(_none);
      await tester.pump(const Duration(seconds: 5));
      expect(said, [ConnectionNotice.offline]);
      watch.dispose();
    });

    testWidgets('a stale report is checked before it is said', (tester) async {
      start();
      await tester.pump();
      changes.add(_none);
      await tester.pump(const Duration(seconds: 5));
      expect(said, isEmpty);
      watch.dispose();
    });

    testWidgets('no network from the start', (tester) async {
      now = _none;
      start();
      await tester.pump();
      await tester.pump(_drop);
      expect(said, [ConnectionNotice.offline]);
      watch.dispose();
    });

    testWidgets('a check that fails says nothing', (tester) async {
      watch = ConnectionWatch(
        changes: changes.stream,
        check: () async => throw StateError('no plugin'),
      );
      await tester.pump(_drop);
      expect(watch.value, ConnectionNotice.none);
      watch.dispose();
    });
  });

  group('the pill', () {
    late GoRouter router;
    var taps = 0;

    setUp(() async {
      await getIt.reset();
      taps = 0;
      getIt.registerSingleton<NavController>(
        NavController()
          ..tabIndexResolver = ((id) => id == TabId.shorts ? 2 : -1),
      );
      Widget page(String name) => Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => taps++,
            child: SizedBox(width: 400, height: 120, child: Text(name)),
          ),
        ),
      );
      router = GoRouter(
        initialLocation: '/main',
        routes: [
          for (final path in ['/main', '/detail', '/player'])
            GoRoute(path: path, builder: (_, _) => page(path)),
        ],
      );
    });

    tearDown(() async {
      router.dispose();
      await getIt.reset();
    });

    Future<void> app(WidgetTester tester) async {
      start();
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (_, child) =>
              ConnectionPill(watch: watch, router: router, child: child!),
        ),
      );
      await tester.pumpAndSettle();
    }

    final offline = find.text('general.no_internet');
    final back = find.text('general.back_online');

    testWidgets('comes, turns, and goes', (tester) async {
      await app(tester);
      expect(offline, findsNothing);
      report(_none);
      await tester.pump(_drop);
      await tester.pumpAndSettle();
      expect(offline, findsOneWidget);

      report(_wifi);
      await tester.pump(_return);
      await tester.pump(const Duration(milliseconds: 300));
      expect(back, findsOneWidget);
      expect(offline, findsNothing);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(back, findsNothing);
      await tester.pumpWidget(const SizedBox());
      watch.dispose();
    });

    testWidgets('lets touches through', (tester) async {
      await app(tester);
      report(_none);
      await tester.pump(_drop);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getCenter(offline));
      expect(taps, 1);
      await tester.pumpWidget(const SizedBox());
      watch.dispose();
    });

    testWidgets('stays off the player and Shorts, and waits for the way out', (
      tester,
    ) async {
      await app(tester);
      router.push('/player');
      await tester.pumpAndSettle();
      report(_none);
      await tester.pump(_drop);
      await tester.pumpAndSettle();
      expect(offline, findsNothing);

      router.pop();
      await tester.pumpAndSettle();
      expect(offline, findsOneWidget);

      getIt<NavController>().goTo(2);
      await tester.pumpAndSettle();
      expect(offline, findsNothing);
      await tester.pumpWidget(const SizedBox());
      watch.dispose();
    });
  });
}
