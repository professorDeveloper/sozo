// The window of a first launch, and that a saved one is left alone.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/system/desktop_window.dart';

void main() {
  test('most of a laptop screen, no more than a page needs of a monitor', () {
    Rect on(double w, double h) =>
        DesktopWindow.firstWindow(Rect.fromLTWH(0, 0, w, h));
    expect(on(1366, 720).size, const Size(1161.1, 612));
    expect(on(1920, 1040).size, const Size(1440, 884));
    expect(on(3840, 2100).size, const Size(1440, 900));
    // Scaled so far up that less than the least window is free.
    expect(on(780, 500).size, DesktopWindow.minimumSize);
    expect(on(780, 500).topLeft, Offset.zero);
  });

  test('in the middle of what is free, wherever that is', () {
    const area = Rect.fromLTWH(-1920, 40, 1920, 1040);
    expect(DesktopWindow.firstWindow(area).center, area.center);
  });

  group('at start', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    late Directory dir;
    late List<Map<Object?, Object?>> moves;

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('window');
      Hive.init(dir.path);
      await Hive.openBox(AppConstants.settingsBox);
      moves = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const display = {
        'id': '1',
        'name': 'Laptop',
        'size': {'width': 1366.0, 'height': 768.0},
        'visiblePosition': {'dx': 0.0, 'dy': 0.0},
        'visibleSize': {'width': 1366.0, 'height': 720.0},
        'scaleFactor': 1,
      };
      messenger
        ..setMockMethodCallHandler(
          const MethodChannel('dev.leanflutter.plugins/screen_retriever'),
          (call) async => switch (call.method) {
            'getPrimaryDisplay' => display,
            'getAllDisplays' => {
              'displays': [display],
            },
            _ => null,
          },
        )
        ..setMockMethodCallHandler(const MethodChannel('window_manager'), (
          call,
        ) async {
          if (call.method == 'setBounds') moves.add(call.arguments as Map);
          return null;
        });
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      dir.deleteSync(recursive: true);
    });

    test('the first time, the window is sized for the screen', () async {
      await DesktopWindow.restoreGeometry();
      expect(moves.single['width'], closeTo(1161.1, 0.01));
      expect(moves.single['x'], closeTo(102.45, 0.01));
      expect(moves.single['y'], 54);
    });

    test('after that, it is the one the viewer left', () async {
      await Hive.box(AppConstants.settingsBox).put(
        'desktop_window_geometry',
        '{"x":10,"y":20,"w":900,"h":600,"maximized":false,"displays":""}',
      );
      await DesktopWindow.restoreGeometry();
      expect(moves.single['width'], 900);
      expect(moves.single['x'], 10);
    });
  });
}
