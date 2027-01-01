import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/search/domain/entities/cross_search_result.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';

class _Js implements JsRuntimeService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Mangayomi implements MangayomiBridge {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Health implements SourceHealthStore {
  @override
  Duration budgetFor(
    String id,
    Duration base, {
    bool deliberate = false,
    String? key,
  }) => base;
  @override
  Future<void> record(
    String id, {
    required bool succeeded,
    required Duration elapsed,
    required Duration budget,
    Duration? honestBudget,
  }) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers with [codes] in turn, and with a film once they run out.
class _Server implements HttpClientAdapter {
  _Server(this.codes, {this.retryAfter = '0'});
  final List<int> codes;
  final String? retryAfter;
  int asked = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final code = asked < codes.length ? codes[asked] : 200;
    asked++;
    return ResponseBody.fromString(
      jsonEncode(
        code == 200
            ? {
                'items': [
                  {'title': 'Charade', 'contentUrl': '/charade'},
                ],
                'page': 1,
                'totalPages': 1,
              }
            : {'message': 'busy'},
      ),
      code,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        if (code != 200 && retryAfter != null) 'retry-after': [retryAfter!],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<ProviderSearchResult> ask(_Server server) => CrossSearchEngine(
    jsRuntime: _Js(),
    dataSource: SearchDataSource(
      dio: Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = server,
    ),
    mangayomi: _Mangayomi(),
    health: _Health(),
  ).searchProvider(
    const ProviderRef(
      id: 'rezka',
      name: 'Rezka',
      kind: ProviderKind.server,
    ),
    'charade',
  );

  test('a server too busy for a moment is asked once more', () async {
    for (final code in [503, 429]) {
      final server = _Server([code]);
      final found = await ask(server);
      expect(found.status, ProviderSearchStatus.ok, reason: '$code');
      expect(server.asked, 2);
    }
  });

  test('once more, and not for ever', () async {
    final server = _Server([503, 503, 503]);
    expect((await ask(server)).status, ProviderSearchStatus.error);
    expect(server.asked, 2);
  });

  test('a source that fails is not asked again', () async {
    final down = _Server([503], retryAfter: null);
    expect((await ask(down)).status, ProviderSearchStatus.error);
    expect(down.asked, 1);
    final gone = _Server([500]);
    expect((await ask(gone)).status, ProviderSearchStatus.error);
    expect(gone.asked, 1);
  });

  test('however long the server asks for, nobody waits more than 4 s', () {
    Duration? wait(String after) => CrossSearchEngine.busyWait(
      DioException(
        requestOptions: RequestOptions(),
        response: Response(
          requestOptions: RequestOptions(),
          statusCode: 503,
          headers: Headers.fromMap({
            'retry-after': [after],
          }),
        ),
      ),
    );
    expect(wait('3'), const Duration(seconds: 3));
    expect(wait('90'), const Duration(seconds: 4));
  });
}
