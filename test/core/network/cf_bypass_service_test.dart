// A check that has ended has to reach whoever waits for it. It did not: the
// source behind it stayed on its spinner until a much longer timeout.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/network/cf_bypass_service.dart';

class _Service extends CfBypassService {
  final runs = <Completer<String?>>[];

  @override
  Future<String?> runSolve({
    required String host,
    required String url,
    required String userAgent,
    required Duration timeout,
  }) {
    runs.add(Completer());
    return runs.last.future;
  }

  Future<String?> ask(String host) =>
      solve(host: host, url: 'https://$host/', userAgent: 'test');
}

void main() {
  const soon = Duration(seconds: 1);

  for (final answer in ['cf_clearance=ok', null]) {
    test('the answer "$answer" comes back', () async {
      final service = _Service();
      final asked = service.ask('a.test');
      service.runs.single.complete(answer);
      expect(await asked.timeout(soon), answer);
    });
  }

  test('two callers share one check, and the next one is new', () async {
    final service = _Service();
    final both = [service.ask('a.test'), service.ask('a.test')];
    expect(service.runs, hasLength(1));
    service.runs.single.complete('x');
    expect(await Future.wait(both).timeout(soon), ['x', 'x']);

    unawaited(service.ask('a.test'));
    expect(service.runs, hasLength(2));
  });

  test('a check that fails says so and is not kept', () async {
    final service = _Service();
    final asked = service.ask('a.test');
    service.runs.single.completeError(StateError('no web view'));
    await expectLater(asked.timeout(soon), throwsStateError);
    unawaited(service.ask('a.test'));
    expect(service.runs, hasLength(2));
  });
}
