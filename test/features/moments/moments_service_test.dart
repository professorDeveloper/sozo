import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';

Moment _moment(
  String id, {
  String url = '/film',
  int at = 60000,
  int? episode,
}) => Moment(
  id: id,
  contentUrl: url,
  provider: 'vidapi',
  title: 'Charade',
  positionMs: at,
  durationMs: 600000,
  episode: episode,
  savedAt: 1,
);

Future<Uint8List> _picture(int width) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const ui.Color(0xFF336699), ui.BlendMode.src);
  final image = await recorder.endRecording().toImage(width, width * 9 ~/ 16);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late MomentsService moments;

  Directory pictures() => Directory('${dir.path}/pictures');
  List<String> files() => pictures().existsSync()
      ? [for (final f in pictures().listSync()) f.uri.pathSegments.last]
      : [];

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('sozo_moments_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.settingsBox);
    moments = MomentsService(pictures: () async => pictures());
  });
  tearDown(() async {
    await Hive.close();
    dir.deleteSync(recursive: true);
  });

  test('a moment comes back as it was saved, the newest first', () async {
    await moments.save(_moment('a', at: 5000));
    await moments.save(_moment('b', url: '/show', episode: 3, at: 90000));
    final all = MomentsService(pictures: () async => pictures()).all();
    expect([for (final m in all) m.id], ['b', 'a']);
    expect(all.first.episode, 3);
    expect(all.first.at, const Duration(seconds: 90));
    expect(all.last.progress, closeTo(5 / 600, 0.0001));
  });

  test('the same scene saved twice is kept once', () async {
    await moments.save(_moment('a', at: 60000));
    await moments.save(_moment('b', at: 62000));
    expect([for (final m in moments.all()) m.id], ['b']);
    await moments.save(_moment('c', at: 70000));
    await moments.save(_moment('d', at: 70000, episode: 2));
    expect(moments.all(), hasLength(3));
  });

  test('a title lists its own, in the order they come', () async {
    await moments.save(_moment('late', episode: 2, at: 1000));
    await moments.save(_moment('end', episode: 1, at: 500000));
    await moments.save(_moment('start', episode: 1, at: 1000));
    await moments.save(_moment('other', url: '/other'));
    expect(
      [
        for (final m in moments.of({'/film', '/alias'})) m.id,
      ],
      ['start', 'end', 'late'],
    );
  });

  test('a title in the private list is not on the page of every moment', () {
    return moments.save(_moment('a', url: '/secret')).then((_) async {
      await moments.save(_moment('b'));
      final shown = moments.visible(isPrivate: (url) => url == '/secret');
      expect([for (final m in shown) m.id], ['b']);
      expect(moments.of({'/secret'}), hasLength(1));
    });
  });

  test('a full-size frame is kept small, and goes with its moment', () async {
    await moments.open();
    await moments.save(_moment('a'));
    await moments.keepPicture('a', await _picture(1920));
    final kept = moments.pictureOf('a')!;
    final image = await ui.ImageDescriptor.encoded(
      await ui.ImmutableBuffer.fromUint8List(kept.readAsBytesSync()),
    );
    expect(image.width, 480);
    await moments.remove('a');
    expect(moments.pictureOf('a'), isNull);
    expect(files(), isEmpty);
  });

  test('a picture that arrives after its moment was removed is not '
      'kept', () async {
    await moments.save(_moment('a'));
    await moments.remove('a');
    await moments.keepPicture('a', await _picture(100));
    expect(files(), isEmpty);
  });

  test('only so many are kept, and the oldest go first', () async {
    for (var i = 0; i < MomentsService.most + 5; i++) {
      await moments.save(_moment('$i', at: i * 10000));
    }
    final all = moments.all();
    expect(all, hasLength(MomentsService.most));
    expect(all.first.id, '${MomentsService.most + 4}');
    expect(all.last.id, '5');
  });

  test('pictures no profile lists any more are dropped', () async {
    await moments.save(_moment('mine'));
    await moments.keepPicture('mine', await _picture(100));
    await Hive.box(
      AppConstants.settingsBox,
    ).put('moments@p_kid', [_moment('kid').toJson()]);
    File('${pictures().path}/kid').writeAsBytesSync([1]);
    File('${pictures().path}/gone').writeAsBytesSync([1]);
    final next = MomentsService(pictures: () async => pictures());
    await next.open();
    expect(files(), unorderedEquals(['mine', 'kid']));
  });

  test('signing out leaves nothing', () async {
    await moments.save(_moment('a'));
    await moments.keepPicture('a', await _picture(100));
    await moments.clear();
    expect(moments.all(), isEmpty);
    expect(files(), isEmpty);
  });

  test('each profile has its own', () {
    expect(
      ProfileScope.keyFor(MomentsService.storageKey, 'kid'),
      'moments@p_kid',
    );
  });

  test('the time reads like a clock', () {
    expect(momentTime(const Duration(seconds: 5)), '0:05');
    expect(momentTime(const Duration(minutes: 42, seconds: 17)), '42:17');
    expect(
      momentTime(const Duration(hours: 1, minutes: 2, seconds: 9)),
      '1:02:09',
    );
  });
}
