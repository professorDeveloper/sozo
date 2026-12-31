import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/player/media_controller.dart';
import 'package:soplay/core/player/mpv_auto_quality.dart';
import 'package:soplay/core/player/source_ladder.dart';
import 'package:soplay/core/player/weak_pc.dart';
import 'package:soplay/features/detail/domain/entities/video_source_entity.dart';

void main() {
  Duration s(int v) => Duration(seconds: v);
  PlaybackLoad load(int dropped, {double fps = 24}) =>
      PlaybackLoad(dropped: dropped, fps: fps, hwdec: 'd3d11va');

  test('Windows decodes with the methods mpv supports', () {
    expect(
      mediaKitVideoConfiguration(isLinux: false, isWindows: true).hwdec,
      'auto-safe',
    );
  });

  test('the cache is memory, and 128 MiB of it at most', () {
    expect(kDesktopCacheOptions['cache-on-disk'], 'no');
    final total =
        int.parse(kDesktopCacheOptions['demuxer-max-bytes']!) +
        int.parse(kDesktopCacheOptions['demuxer-max-back-bytes']!);
    expect(total, lessThanOrEqualTo(128 * 1024 * 1024));
  });

  group('Auto on a plain laptop', () {
    test('a 768p or 1080p display asks for 1080p, a 4K one for everything', () {
      expect(autoCeilingFor(768), 1080);
      expect(autoCeilingFor(1080), 1080);
      expect(autoCeilingFor(1440), isNull);
      expect(autoCeilingFor(2160), isNull);
    });

    test('an HLS master opens at 1080p and under', () {
      String start(int? ceiling, {int preference = 0}) =>
          MpvAutoQuality.startBitrate(
            preference: preference,
            network: NetworkKind.unmetered,
            ceiling: ceiling,
          );
      expect(start(1080), kAutoHdBitrate);
      expect(start(null), 'max');
      // A quality somebody picked is not second-guessed.
      expect(
        start(1080, preference: 2160),
        PlayerController.hlsBitrateFor(2160),
      );
    });

    test('of separate files the 1080p one, unless 4K is all there is', () {
      int? pick(List<String> labels, {int? ceiling}) => SourceLadder(
        sources: [
          for (final l in labels)
            VideoSourceEntity(
              quality: l,
              videoUrl: 'https://example.com/$l.mp4',
              isDefault: false,
              accessible: true,
            ),
        ],
        hasDirective: false,
        autoCeiling: ceiling,
      ).next();
      expect(pick(['2160p', '1080p', '720p'], ceiling: 1080), 1);
      expect(pick(['2160p', '1080p', '720p']), 0);
      expect(pick(['2160p'], ceiling: 1080), 0);
      expect(pick(['720p', '480p'], ceiling: 1080), 0);
    });
  });

  group('FrameDropWatch', () {
    /// Feeds one sample every five seconds, [perSample] frames lost in each.
    List<bool> run(FrameDropWatch w, List<int> perSample, {double fps = 24}) {
      var total = 0;
      return [
        for (final (i, lost) in perSample.indexed)
          w.observe(load(total += lost, fps: fps), s(i * 5)),
      ];
    }

    test('two bad samples running are a slow machine', () {
      expect(run(FrameDropWatch(), [0, 0, 0, 40, 40]).last, isTrue);
    });

    test('one hiccup, and a frame here and there, are not', () {
      expect(
        run(FrameDropWatch(), [0, 0, 0, 40, 0, 40, 0]),
        everyElement(false),
      );
      expect(run(FrameDropWatch(), [0, 0, 5, 5, 5, 5, 5]), everyElement(false));
    });

    test('the start, and the seconds after a seek, do not count', () {
      final w = FrameDropWatch();
      expect(run(w, [60, 60]), everyElement(false));
      w.restart();
      expect(w.observe(load(400), s(11)), isFalse);
      expect(w.observe(load(500), s(16)), isFalse);
    });

    test('50 frames a second lose more before it matters', () {
      expect(
        run(FrameDropWatch(), [0, 0, 0, 20, 20, 20], fps: 50),
        everyElement(false),
      );
    });
  });

  group('what is asked of the machine next', () {
    PcRelief? next({
      String hwdec = 'd3d11va',
      int? height = 1080,
      bool canLower = true,
      Set<PcRelief> done = const {},
    }) => nextRelief(
      hwdec: hwdec,
      height: height,
      canLower: canLower,
      done: done,
    );

    test('4K goes down first', () {
      expect(next(height: 2160), PcRelief.lowerQuality);
    });

    test('at 1080p, copying before a poorer picture', () {
      expect(next(), PcRelief.copyBack);
      expect(next(done: {PcRelief.copyBack}), PcRelief.lowerQuality);
    });

    test('software decoding has nothing to copy', () {
      expect(next(hwdec: 'no'), PcRelief.lowerQuality);
      expect(next(hwdec: 'd3d11va-copy'), PcRelief.lowerQuality);
    });

    test('a file of one quality: skipping frames, then nothing', () {
      expect(next(hwdec: 'no', canLower: false), PcRelief.skipFrames);
      expect(
        next(hwdec: 'no', canLower: false, done: {PcRelief.skipFrames}),
        isNull,
      );
    });
  });
}
