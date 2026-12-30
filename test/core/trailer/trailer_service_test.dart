import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/trailer/trailer_query.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/core/trailer/trailer_title_lookup.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _id = 'dQw4w9WgXcQ';

class _Muxed implements MuxedStreamInfo {
  @override
  VideoQuality get videoQuality => VideoQuality.medium360;
  @override
  VideoResolution get videoResolution => const VideoResolution(640, 360);
  @override
  Framerate get framerate => const Framerate(24);
  @override
  Uri get url => Uri.parse('https://example.test/trailer.mp4');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Only the streams answer: asking for anything else of a video throws.
class _Youtube implements YoutubeExplode, VideoClient {
  @override
  VideoClient get videos => this;
  @override
  final _Streams streamsClient = _Streams();
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Streams implements StreamClient {
  int asked = 0;
  Object? error;
  Completer<void>? hold;

  @override
  Future<StreamManifest> getManifest(
    dynamic videoId, {
    bool fullManifest = false,
    List<YoutubeApiClient>? ytClients,
    bool requireWatchPage = true,
  }) async {
    asked++;
    await hold?.future;
    if (error case final e?) throw e;
    return StreamManifest([_Muxed()]);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Titles implements TrailerTitleLookup {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Streams youtube;
  late DateTime clock;
  late TrailerService service;

  setUp(() {
    final client = _Youtube();
    youtube = client.streamsClient;
    clock = DateTime(2026);
    service = TrailerService(
      client: client,
      titles: _Titles(),
      now: () => clock,
    );
  });

  test('the button and the header share one request', () async {
    youtube.hold = Completer<void>();
    const query = TrailerQuery(
      title: 'Dune',
      year: 2021,
      isSerial: false,
      youtubeId: _id,
    );
    final both = Future.wait([
      service.resolveFor(query),
      service.resolveFor(query),
    ]);
    await pumpEventQueue();
    youtube.hold!.complete();
    final [button, header] = await both;
    expect(youtube.asked, 1);
    expect(button, same(header));
    expect(button!.title, 'Dune');
    expect(button.streamUrl, 'https://example.test/trailer.mp4');

    await service.resolve(_id);
    expect(youtube.asked, 1);
  });

  test('a lost connection is forgotten soon', () async {
    youtube.error = Exception('Connection closed');
    expect(await service.resolve(_id), isNull);
    expect(await service.resolve(_id), isNull);
    expect(youtube.asked, 1);

    youtube.error = null;
    clock = clock.add(TrailerService.retryAfter);
    expect(await service.resolve(_id), isNotNull);
  });

  test('a video that does not play here is still on YouTube', () async {
    const query = TrailerQuery(
      title: 'Dune',
      year: 2021,
      isSerial: false,
      youtubeId: _id,
    );
    youtube.error = ArgumentError('No host specified in URI');
    expect(await service.resolveFor(query), isNull);
    expect(
      await service.pageFor(query),
      Uri.parse('https://www.youtube.com/watch?v=$_id'),
    );
    youtube.error = null;
    clock = clock.add(TrailerService.retryAfter);
    expect(await service.resolveFor(query), isNotNull);
  });

  test('a deleted one is not', () async {
    const query = TrailerQuery(
      title: 'Dune',
      year: 2021,
      isSerial: false,
      youtubeId: _id,
    );
    youtube.error = VideoUnavailableException('gone');
    expect(await service.resolveFor(query), isNull);
    expect(await service.pageFor(query), isNull);
  });

  test('a video that is gone stays gone', () async {
    youtube.error = VideoUnavailableException('gone');
    expect(await service.resolve(_id), isNull);
    clock = clock.add(const Duration(minutes: 10));
    expect(await service.resolve(_id), isNull);
    expect(youtube.asked, 1);
  });
}
