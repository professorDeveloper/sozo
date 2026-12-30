import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/services/prepared_stream.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';

class _Source implements DetailRepository {
  final asked = <String>[];
  Completer<void>? hold;
  String url = 'https://cdn.test/1.mp4';

  @override
  Future<Result<MediaResolveEntity>> resolveMedia({
    required String ref,
    required String provider,
    String? lang,
  }) async {
    asked.add('$provider $ref $lang');
    await hold?.future;
    return Success(MediaResolveEntity(videoUrl: url, headers: const {}));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Source source;
  var enabled = true;
  var unmetered = true;
  var now = DateTime(2027);

  PreparedStream build() => PreparedStream(
    resolve: ResolveMediaUseCase(source),
    enabled: () => enabled,
    unmetered: () async => unmetered,
    now: () => now,
  );

  setUp(() {
    source = _Source();
    enabled = true;
    unmetered = true;
    now = DateTime(2027);
  });

  test('is handed over once', () async {
    final stream = build();
    await stream.prepare(provider: 'src', ref: 'a', lang: 'sub');
    expect(stream.isReady(provider: 'src', ref: 'a', lang: 'sub'), isTrue);
    final media = await stream.take(provider: 'src', ref: 'a', lang: 'sub');
    expect(media?.videoUrl, source.url);
    expect(stream.isReady(provider: 'src', ref: 'a', lang: 'sub'), isFalse);
  });

  test('another language is another stream', () async {
    final stream = build();
    await stream.prepare(provider: 'src', ref: 'a', lang: 'sub');
    expect(stream.isReady(provider: 'src', ref: 'a', lang: 'dub'), isFalse);
  });

  test('Play waits for one still on its way instead of asking again', () async {
    final stream = build();
    source.hold = Completer();
    unawaited(stream.prepare(provider: 'src', ref: 'a'));
    await pumpEventQueue();
    final taken = stream.take(provider: 'src', ref: 'a');
    source.hold!.complete();
    expect((await taken)?.videoUrl, source.url);
    expect(source.asked, hasLength(1));
  });

  test('a link grows old', () async {
    final stream = build();
    await stream.prepare(provider: 'src', ref: 'a');
    now = now.add(const Duration(minutes: 6));
    expect(stream.isReady(provider: 'src', ref: 'a'), isFalse);
  });

  test('nothing is looked up on mobile data or when turned off', () async {
    final stream = build();
    unmetered = false;
    await stream.prepare(provider: 'src', ref: 'a');
    unmetered = true;
    enabled = false;
    await stream.prepare(provider: 'src', ref: 'a');
    expect(source.asked, isEmpty);
  });

  test('an answer with no link is no answer', () async {
    final stream = build();
    source.url = '';
    await stream.prepare(provider: 'src', ref: 'a');
    expect(await stream.take(provider: 'src', ref: 'a'), isNull);
  });
}
