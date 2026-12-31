import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/desktop_window.dart';
import 'package:soplay/core/system/mini_window_place.dart';

void main() {
  const laptop = Rect.fromLTWH(0, 0, 1366, 728);
  const second = Rect.fromLTWH(1366, 0, 1920, 1040);

  Rect place({Rect? saved, List<Rect> displays = const [laptop], Rect? home}) =>
      miniWindowPlace(
        aspect: 16 / 9,
        home: home ?? laptop,
        saved: saved,
        displays: displays,
      );

  test('the first time, the bottom right corner of the same monitor', () {
    final r = place();
    expect(r.right, closeTo(laptop.right - 24, 1));
    expect(r.bottom, closeTo(laptop.bottom - 24, 1));
    expect(r.width / r.height, closeTo(16 / 9, 0.02));
    final onSecond = place(displays: const [laptop, second], home: second);
    expect(second.contains(onSecond.center), isTrue);
  });

  test('after that, where it was left', () {
    const saved = Rect.fromLTWH(40, 60, 500, 281);
    final r = place(saved: saved);
    expect(r.topLeft, saved.topLeft);
    expect(r.width, closeTo(500, 1));
  });

  test('a monitor that is gone does not take the window with it', () {
    final r = place(saved: const Rect.fromLTWH(2400, 500, 500, 281));
    expect(laptop.contains(r.topLeft), isTrue);
    expect(laptop.contains(r.bottomRight - const Offset(1, 1)), isTrue);
  });

  test('when leaving the window floats the video, and when it does not', () {
    bool floats({
      bool playing = true,
      bool casting = false,
      bool dialog = false,
      bool pinned = false,
      bool closing = false,
      bool fullscreen = false,
      int displays = 1,
    }) => floatsWhenLeaving(
      playing: playing,
      casting: casting,
      dialogOpen: dialog,
      pinned: pinned,
      closing: closing,
      fullscreen: fullscreen,
      displays: displays,
    );
    expect(floats(), isTrue);
    expect(floats(playing: false), isFalse);
    expect(floats(casting: true), isFalse);
    expect(floats(dialog: true), isFalse);
    expect(floats(pinned: true), isFalse);
    expect(floats(closing: true), isFalse);
    expect(floats(fullscreen: true), isTrue);
    expect(floats(fullscreen: true, displays: 2), isFalse);
  });

  group('closing the window', () {
    test('saves first, hides at once, and waits for the save', () async {
      final log = <String>[];
      final saved = Completer<void>();
      Future<void> save() async {
        log.add('save');
        await saved.future;
        log.add('saved');
      }

      DesktopWindow.addBeforeClose(save);
      addTearDown(() => DesktopWindow.removeBeforeClose(save));
      final done = DesktopWindow.runBeforeClose(
        limit: const Duration(seconds: 5),
        hide: () async => log.add('hidden'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(log, ['save', 'hidden']);
      saved.complete();
      await done;
      expect(log.last, 'saved');
    });

    test('a save that hangs does not keep the app alive', () async {
      Future<void> stuck() => Completer<void>().future;
      DesktopWindow.addBeforeClose(stuck);
      addTearDown(() => DesktopWindow.removeBeforeClose(stuck));
      await DesktopWindow.runBeforeClose(
        limit: const Duration(milliseconds: 60),
        hide: () async {},
      ).timeout(const Duration(seconds: 2));
    });
  });
}
