import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';

import 'stremio_fakes.dart';

void main() {
  const url = 'https://a.example/manifest.json';
  final addon = addonAt(url, manifestJson());

  Future<StremioErrorKind?> failure(Future<Object?> f) async {
    try {
      await f;
      return null;
    } on StremioException catch (e) {
      return e.kind;
    }
  }

  test('each way a manifest can fail has its own reason', () async {
    Future<StremioErrorKind?> ask(Object? body) => failure(
      fakeClient(FakeAddons({'a.example/manifest.json': body})).manifest(url),
    );
    expect(await ask(manifestJson()), isNull);
    expect(await ask(404), StremioErrorKind.notAddon);
    expect(await ask({'hello': 1}), StremioErrorKind.notAddon);
    expect(await ask(503), StremioErrorKind.server);
    expect(
      await ask('<!doctype html><title>Hi</title>'),
      StremioErrorKind.server,
    );
    expect(
      await ask((Uri _) => throw StateError('no route to host')),
      StremioErrorKind.unreachable,
    );
  });

  test('an error never carries the address', () async {
    final client = fakeClient(FakeAddons());
    try {
      await client.manifest('https://a.example/s3cret/manifest.json');
      fail('expected a failure');
    } catch (e) {
      expect('$e', isNot(contains('s3cret')));
    }
  });

  test('the same question at once is one request, and is kept', () async {
    var now = DateTime(2026);
    final web = FakeAddons({
      'a.example/stream/movie/tt1.json': {
        'streams': [
          {'url': 'https://v.example/1.mp4'},
        ],
      },
    });
    final client = fakeClient(web, now: () => now);
    await Future.wait([
      client.streams(addon, 'movie', 'tt1'),
      client.streams(addon, 'movie', 'tt1'),
    ]);
    await client.streams(addon, 'movie', 'tt1');
    expect(web.requests, hasLength(1));

    now = now.add(const Duration(minutes: 1));
    await client.streams(addon, 'movie', 'tt1');
    expect(web.requests, hasLength(2));
  });

  test('a failure is asked again', () async {
    final web = FakeAddons({'a.example/stream/movie/tt1.json': 500});
    final client = fakeClient(web);
    expect(
      await failure(client.streams(addon, 'movie', 'tt1')),
      StremioErrorKind.server,
    );
    web.routes['a.example/stream/movie/tt1.json'] = {'streams': <Object>[]};
    expect(await client.streams(addon, 'movie', 'tt1'), isEmpty);
  });

  test('a missing page or stream list is an answer, not an error', () async {
    final client = fakeClient(FakeAddons());
    expect(await client.meta(addon, 'movie', 'tt9'), isNull);
    expect(await client.streams(addon, 'movie', 'tt9'), isEmpty);
    expect(await client.subtitles(addon, 'movie', 'tt9'), isEmpty);
  });

  test('an addon that never answers is given up on', () {
    fakeAsync((async) {
      final never = Completer<Object?>().future;
      final client = fakeClient(
        FakeAddons({
          'a.example/stream/movie/tt1.json': never,
          'a.example/subtitles/movie/tt1.json': never,
        }),
      );
      StremioErrorKind? streams, subtitles;
      failure(client.streams(addon, 'movie', 'tt1')).then((k) => streams = k);
      failure(
        client.subtitles(addon, 'movie', 'tt1'),
      ).then((k) => subtitles = k);
      async.elapse(StremioClient.subtitleTimeout);
      expect((streams, subtitles), (null, StremioErrorKind.timeout));
      async.elapse(StremioClient.streamTimeout);
      expect(streams, StremioErrorKind.timeout);
    });
  });

  test('a large answer is read whole', () async {
    final client = fakeClient(
      FakeAddons({
        'a.example/meta/series/tt1.json': {
          'meta': {
            'id': 'tt1',
            'name': 'Long',
            'videos': [
              for (var i = 0; i < 6000; i++)
                {'id': 'tt1:1:$i', 'title': 'Episode number $i of many'},
            ],
          },
        },
      }),
    );
    final meta = await client.meta(addon, 'series', 'tt1');
    expect(meta!['videos'], hasLength(6000));
  });
}
