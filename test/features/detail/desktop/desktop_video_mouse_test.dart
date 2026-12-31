import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/desktop_mouse.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_player_menu.dart';
import 'package:soplay/features/detail/presentation/widgets/desktop_video_mouse.dart';

void main() {
  const pic = Offset(500, 300);
  late List<String> log;
  late int childBuilds;

  Widget host({
    bool shown = true,
    bool hidePointer = false,
    Widget? child,
    VoidCallback? onMove,
    bool canHold = false,
  }) => MaterialApp(
    home: Material(
      child: DesktopVideoMouse(
        controlsShown: shown,
        hidePointer: hidePointer,
        onTogglePlay: () => log.add('play'),
        onDoubleClick: () => log.add('full'),
        onMove: onMove ?? () => log.add('move'),
        onLeave: () => log.add('leave'),
        onTouchTap: () => log.add('touch'),
        onVolumeSteps: (n) => log.add('volume $n'),
        onMenu: (at) => log.add('menu ${at.dx.round()},${at.dy.round()}'),
        onDragWindow: () => log.add('drag'),
        onHoldStart: canHold ? (_) => log.add('fast') : null,
        onHoldEnd: (_) => log.add('normal'),
        child:
            child ??
            Builder(
              builder: (_) {
                childBuilds++;
                return const SizedBox.expand();
              },
            ),
      ),
    ),
  );

  setUp(() {
    log = [];
    childBuilds = 0;
  });

  Future<void> click(
    WidgetTester tester, [
    Offset at = pic,
    int buttons = kPrimaryButton,
    Offset slip = Offset.zero,
  ]) async {
    final g = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    if (slip != Offset.zero) await g.moveBy(slip);
    await g.up();
  }

  testWidgets('a click plays or pauses, once the double click is ruled out', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await click(tester);
    await tester.pump(const Duration(milliseconds: 200));
    expect(log, isEmpty);
    await tester.pump(const Duration(milliseconds: 60));
    expect(log, ['play']);
  });

  testWidgets('a double click goes full screen and never pauses', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await click(tester);
    await tester.pump(const Duration(milliseconds: 120));
    await click(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['full']);
  });

  testWidgets('a click that slips a few pixels is still a click', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await click(tester, pic, kPrimaryButton, const Offset(5, 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['play']);
  });

  testWidgets('holding the button is faster until it is let go, not a click', (
    tester,
  ) async {
    await tester.pumpWidget(host(shown: false, canHold: true));
    final g = await tester.startGesture(pic, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 600));
    expect(log, ['fast']);
    // The controls coming up meanwhile must not leave it fast.
    await tester.pumpWidget(host());
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['fast', 'normal']);
  });

  testWidgets('dragging the picture moves the window', (tester) async {
    await tester.pumpWidget(host());
    await click(tester, pic, kPrimaryButton, const Offset(60, 10));
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['drag']);
  });

  testWidgets('a button inside answers at once, and alone', (tester) async {
    await tester.pumpWidget(
      host(
        child: Center(
          child: TextButton(
            onPressed: () => log.add('button'),
            child: const Text('Next'),
          ),
        ),
      ),
    );
    await click(tester, tester.getCenter(find.text('Next')));
    expect(log, ['button']);
    await tester.pump(const Duration(seconds: 1));
    expect(log, ['button']);
  });

  testWidgets('the wheel changes the volume; a list inside keeps its own', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final mouse = TestPointer(1, PointerDeviceKind.mouse)..hover(pic);
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    expect(log, ['volume 1', 'volume -1']);

    log.clear();
    await tester.pumpWidget(
      host(
        child: ListView(
          children: [
            for (var i = 0; i < 60; i++) SizedBox(height: 40, key: ValueKey(i)),
          ],
        ),
      ),
    );
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
    expect(log, isEmpty);
  });

  testWidgets('two fingers up on a touchpad is louder', (tester) async {
    await tester.pumpWidget(host());
    final pad = TestPointer(2, PointerDeviceKind.trackpad);
    await tester.sendEventToBinding(pad.panZoomStart(pic));
    for (var i = 1; i <= 4; i++) {
      await tester.sendEventToBinding(
        pad.panZoomUpdate(pic, pan: Offset(0, -10.0 * i)),
      );
    }
    await tester.sendEventToBinding(pad.panZoomEnd());
    expect(log, ['volume 1']);
  });

  testWidgets('a right click opens the menu where the mouse is', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await click(tester, pic, kSecondaryButton);
    await tester.pump(const Duration(milliseconds: 300));
    expect(log, ['menu 500,300']);
  });

  testWidgets('a finger on a touch screen brings the controls up', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    await tester.tapAt(pic);
    expect(log, ['touch']);
  });

  testWidgets('the pointer hides with the controls and wakes on a real move', (
    tester,
  ) async {
    await tester.pumpWidget(host());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: pic);
    await mouse.moveTo(pic + const Offset(1, 0));
    MouseCursor? cursor() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
    expect(cursor(), isNot(SystemMouseCursors.none));

    await tester.pumpWidget(host(shown: false, hidePointer: true));
    await tester.pump();
    expect(cursor(), SystemMouseCursors.none);
    log.clear();
    await mouse.moveTo(pic + const Offset(2, 1));
    expect(log, isEmpty);
    await mouse.moveTo(pic + const Offset(12, 1));
    expect(log, ['move']);
    await mouse.moveTo(const Offset(-10, -10));
    expect(log.last, 'leave');
  });

  testWidgets('controls go 2.5 s after the mouse stops or leaves', (
    tester,
  ) async {
    var shown = true;
    late StateSetter set;
    final idle = ControlsIdle(
      isPlaying: () => true,
      mayHide: () => true,
      hide: () => set(() => shown = false),
    );
    addTearDown(idle.cancel);
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (_, s) {
          set = s;
          return host(
            shown: shown,
            hidePointer: !shown,
            onMove: () {
              if (!shown) set(() => shown = true);
              idle.poke();
            },
          );
        },
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: pic);
    await mouse.moveTo(pic + const Offset(9, 9));
    await tester.pump(const Duration(milliseconds: 2300));
    expect(shown, isTrue);
    // Out of the window: no more moves come, and they still go.
    await mouse.moveTo(const Offset(-20, 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(shown, isFalse);
  });

  testWidgets('moving the mouse rebuilds nothing under it', (tester) async {
    await tester.pumpWidget(host());
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: pic);
    for (var i = 0; i < 200; i++) {
      await mouse.moveTo(pic + Offset(i.toDouble(), 0));
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(childBuilds, 1);
  });

  testWidgets('the menu opens at the point, and a click outside only closes', (
    tester,
  ) async {
    final key = GlobalKey<DesktopPlayerMenuState>();
    final opened = <bool>[];
    await tester.pumpWidget(
      host(
        child: Stack(
          children: [
            const SizedBox.expand(),
            Positioned(
              left: 0,
              top: 0,
              child: DesktopPlayerMenu(
                key: key,
                onOpenChanged: opened.add,
                entries: () => [
                  [
                    DesktopMenuEntry(
                      label: 'Pause',
                      hint: 'Space',
                      onPick: () => log.add('pause'),
                    ),
                  ],
                  [
                    const DesktopMenuEntry(
                      label: 'Always on top',
                      checked: true,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    key.currentState!.openAt(const Offset(200, 150));
    await tester.pumpAndSettle();
    expect(opened, [true]);
    expect(tester.getTopLeft(find.text('Pause')).dx, greaterThan(200));
    expect(tester.getTopLeft(find.text('Pause')).dx, lessThan(260));

    await click(tester, const Offset(700, 500));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('Pause'), findsNothing);
    expect(opened, [true, false]);
    expect(log.where((e) => e == 'play'), isEmpty);

    key.currentState!.openAt(const Offset(200, 150));
    await tester.pumpAndSettle();
    await click(tester, tester.getCenter(find.text('Pause')));
    await tester.pumpAndSettle();
    expect(log.last, 'pause');
  });
}
