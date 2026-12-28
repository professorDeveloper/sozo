import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/media_controller.dart';
import 'package:video_player/video_player.dart' as vp;

/// A controller that is nothing but the seek-intent rule, so the rule can be
/// checked without a decoder behind it.
class _Intent extends PlayerController with SeekIntent {
  @override
  Future<void> initialize() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setPlaybackSpeed(double speed) async {}

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> setLooping(bool looping) async {}

  @override
  bool get letterboxesInternally => false;

  @override
  Widget buildView({BoxFit fit = BoxFit.contain}) => const SizedBox.shrink();

  @override
  Future<void> dispose() async => super.dispose();
}

/// A platform player whose seeks only finish when the test says so, which is
/// what a zero-tolerance AVPlayer seek on an HLS stream behaves like.
class _Inner extends vp.VideoPlayerController {
  _Inner() : super.networkUrl(Uri.parse('https://example.com/a.m3u8'));

  final List<Duration> seeks = <Duration>[];
  final List<Completer<void>> pending = <Completer<void>>[];

  @override
  Future<void> initialize() async {
    value = value.copyWith(
      duration: const Duration(hours: 2),
      isInitialized: true,
    );
  }

  /// Answered here because the real one reaches for the platform channel,
  /// which no unit test has.
  @override
  bool isAudioTrackSupportAvailable() => false;

  @override
  Future<void> seekTo(Duration position) {
    seeks.add(position);
    final done = Completer<void>();
    pending.add(done);
    return done.future;
  }

  /// What the plugin's 100 ms poll does: push whatever the engine says the
  /// playhead is, seek or no seek.
  void tick(Duration position) {
    value = value.copyWith(position: position);
  }

  void finishSeek() => pending.removeAt(0).complete();
}

void main() {
  group('the seek-intent rule', () {
    test('holds the target until a report lands near it', () {
      final c = _Intent()..noteSeek(const Duration(minutes: 10));
      expect(c.pendingSeekTarget, const Duration(minutes: 10));
      expect(c.suppress(const Duration(minutes: 5)), isTrue);
      expect(c.suppress(const Duration(minutes: 10, seconds: 1)), isFalse);
      c.settle();
      expect(c.pendingSeekTarget, isNull);
      expect(c.suppress(const Duration(minutes: 5)), isFalse);
    });

    test('clamps a requested position to the media', () {
      final c = _Intent()
        ..value = vp.VideoPlayerValue(duration: const Duration(minutes: 30));
      expect(c.clampToMedia(const Duration(minutes: -5)), Duration.zero);
      expect(
        c.clampToMedia(const Duration(minutes: 40)),
        const Duration(minutes: 30),
      );
      expect(
        c.clampToMedia(const Duration(minutes: 7)),
        const Duration(minutes: 7),
      );
    });

    test('a live stream of unknown length only clamps the lower bound', () {
      final c = _Intent();
      expect(c.clampToMedia(const Duration(minutes: -5)), Duration.zero);
      expect(
        c.clampToMedia(const Duration(hours: 9)),
        const Duration(hours: 9),
      );
    });
  });

  group('the platform controller', () {
    test('publishes the seek target before the platform answers', () async {
      final inner = _Inner();
      final player = PlayerController.platform(inner);
      await player.initialize();

      unawaited(player.seekTo(const Duration(minutes: 10)));
      expect(player.value.position, const Duration(minutes: 10));
      expect(player.pendingSeekTarget, const Duration(minutes: 10));

      // The pre-seek playhead, still being polled while AVPlayer works.
      inner.tick(const Duration(minutes: 5));
      expect(player.value.position, const Duration(minutes: 10));

      // The seek has landed; the playhead is the truth again.
      inner.tick(const Duration(minutes: 10, milliseconds: 200));
      expect(player.pendingSeekTarget, isNull);
      expect(
        player.value.position,
        const Duration(minutes: 10, milliseconds: 200),
      );

      inner.finishSeek();
      await player.dispose();
    });

    test('a seek past the end is clamped to the media', () async {
      final inner = _Inner();
      final player = PlayerController.platform(inner);
      await player.initialize();

      unawaited(player.seekTo(const Duration(hours: 3)));
      expect(player.value.position, const Duration(hours: 2));
      expect(inner.seeks.single, const Duration(hours: 2));

      inner.finishSeek();
      await player.dispose();
    });

    test('overlapping seeks collapse to the latest one', () async {
      final inner = _Inner();
      final player = PlayerController.platform(inner);
      await player.initialize();

      unawaited(player.seekTo(const Duration(minutes: 10)));
      unawaited(player.seekTo(const Duration(minutes: 20)));
      unawaited(player.seekTo(const Duration(minutes: 30)));
      await pumpEventQueue();

      // Only the first is in flight: AVPlayer would cancel it for each of the
      // others and report the cancellation as a success.
      expect(inner.seeks, [const Duration(minutes: 10)]);
      expect(player.pendingSeekTarget, const Duration(minutes: 30));

      inner.finishSeek();
      await pumpEventQueue();
      expect(inner.seeks, [
        const Duration(minutes: 10),
        const Duration(minutes: 30),
      ]);
      expect(player.pendingSeekTarget, const Duration(minutes: 30));

      inner.finishSeek();
      await pumpEventQueue();
      expect(inner.seeks.length, 2);
      expect(player.pendingSeekTarget, isNull);

      await player.dispose();
    });
  });
}
