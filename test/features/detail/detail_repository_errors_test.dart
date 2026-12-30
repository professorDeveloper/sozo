// The server's own sentences are Uzbek: a title page that fails says what
// happened in the viewer's words, and keeps the reason a source gave.
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'src';
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Answer implements HttpClientAdapter {
  _Answer(this.status, this.body, this.type);
  final int status;
  final String body;
  final String type;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    body,
    status,
    headers: {
      Headers.contentTypeHeader: [type],
    },
  );

  @override
  void close({bool force = false}) {}
}

DetailRepositoryImpl _repo(
  int status,
  String body, {
  String type = 'application/json',
}) => DetailRepositoryImpl(
  DetailDataSource(
    dio: Dio(BaseOptions(baseUrl: 'https://x.test'))
      ..httpClientAdapter = _Answer(status, body, type),
  ),
  hive: _Hive(),
  mangayomi: _Mangayomi(),
);

Object _error(Result<Object?> r) => (r as Failure).error;

void main() {
  test("the server's own sentence is not shown", () async {
    final repo = _repo(500, '{"message":"Xatolik yuz berdi"}');
    for (final result in [
      await repo.getDetail('u', provider: 'src'),
      await repo.getEpisodes('u', provider: 'src'),
      await repo.resolveMedia(ref: 'r', provider: 'src'),
    ]) {
      expect('${_error(result)}', 'Exception: errors.server');
    }
  });

  test('what a source answered is kept', () async {
    final repo = _repo(
      502,
      '{"message":"Request failed with status code 404"}',
    );
    expect(
      '${_error(await repo.getDetail('u', provider: 'src'))}',
      contains('status code 404'),
    );
  });

  test('a page instead of an answer is a server failure', () async {
    final repo = _repo(502, '<html>Bad gateway</html>', type: 'text/html');
    expect(
      '${_error(await repo.getDetail('u', provider: 'src'))}',
      'Exception: errors.server',
    );
  });

  test('a reason in the message is still read', () async {
    final notice = SourceNotice.values.first;
    final repo = _repo(422, '{"message":"${notice.code}: matn"}');
    final error = _error(await repo.resolveMedia(ref: 'r', provider: 'src'));
    expect((error as SourceNoticeException).notice, notice);
  });
}
