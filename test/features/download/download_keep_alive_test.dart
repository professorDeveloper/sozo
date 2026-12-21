import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/download/data/datasources/download_keep_alive.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/entities/download_kind.dart';
import 'package:soplay/features/download/domain/entities/download_status.dart';

DownloadItem file(String id, int done, {int of = 100}) => DownloadItem(
  id: id,
  contentUrl: 'c',
  provider: 'p',
  title: 'Show $id',
  sourceUrl: 'https://fixture.invalid/$id.m3u8',
  kind: DownloadKind.hls,
  relativePath: id,
  status: DownloadStatus.downloading,
  completedUnits: done,
  totalUnits: of,
  unit: DownloadUnit.forKind(DownloadKind.hls),
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  List<String> methods() => [for (final c in calls) c.method];
  Map<Object?, Object?> last() => calls.last.arguments as Map<Object?, Object?>;

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DownloadKeepAlive.channel, (c) async {
          calls.add(c);
          return null;
        });
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('one file: its own progress, then the phone may sleep', () {
    final k = DownloadKeepAlive()..running(file('1', 40), waiting: 0);
    expect(last()['title'], 'Show 1');
    expect(last()['subtitle'], '40%');
    k
      ..stopped('1')
      ..settle(more: false)
      ..settle(more: false);
    expect(methods(), ['update', 'end']);
  });

  test('a queue is one piece of work: no end between its files', () {
    final k = DownloadKeepAlive()..running(file('1', 100), waiting: 3);
    expect(last()['subtitle'], '1 / 4 · 25%');
    k
      ..stopped('1')
      ..settle(more: true)
      ..running(file('2', 50), waiting: 2);
    expect(last()['subtitle'], '2 / 4 · 37%');
    expect(methods(), isNot(contains('end')));
  });

  test('a file tried again is still one file', () {
    final k = DownloadKeepAlive()
      ..running(file('1', 10), waiting: 1)
      ..stopped('1')
      ..settle(more: true)
      ..running(file('1', 20), waiting: 1);
    expect(last()['subtitle'], '1 / 2 · 10%');
    k.stopped('1');
  });

  test('a size nobody stated does not break the figure', () {
    DownloadKeepAlive().running(file('1', 5, of: 0), waiting: 0);
    expect(last()['fraction'], 0.0);
  });

  test('silent where the platform has a service of its own', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    DownloadKeepAlive()
      ..running(file('1', 10), waiting: 0)
      ..stopped('1')
      ..settle(more: false);
    expect(calls, isEmpty);
  });
}
