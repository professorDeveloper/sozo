import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/frozen_watch.dart';
import 'package:soplay/features/detail/domain/playback/retry_policy.dart';

void main() {
  Duration s(num n) => Duration(milliseconds: (n * 1000).round());

  /// The second it was called frozen at, or null.
  int? run(
    int seconds, {
    bool Function(int)? playing,
    num Function(int)? position,
    num Function(int)? buffered,
    num Function(int)? clock,
  }) {
    final w = FrozenWatch();
    for (var i = 0; i < seconds; i++) {
      final hit = w.observe(
        playing: playing?.call(i) ?? true,
        position: s(position?.call(i) ?? 100),
        bufferedTo: s(buffered?.call(i) ?? 100),
        now: s(clock?.call(i) ?? i),
      );
      if (hit) return i;
    }
    return null;
  }

  test('nothing played and nothing downloaded for twelve seconds', () {
    expect(run(60), 12);
  });

  test('a picture that moves is not frozen', () {
    expect(run(60, position: (i) => i), isNull);
  });

  test('a slow connection still filling the buffer is left alone', () {
    expect(run(60, buffered: (i) => 100 + i ~/ 5), isNull);
  });

  test('a pause is the viewer, not a fault, and starts the count again', () {
    expect(run(60, playing: (_) => false), isNull);
    expect(run(60, playing: (i) => i != 10), 11 + 12);
  });

  test('time asleep in the background does not count', () {
    expect(run(12, clock: (i) => i < 5 ? i : i + 600), isNull);
  });

  test('it is handled as the dropped connection it is', () {
    expect(RetryPolicy.isNetworkDrop(RetryPolicy.frozenStream), isTrue);
    expect(RetryPolicy.isRecoverableError(RetryPolicy.frozenStream), isTrue);
  });
}
