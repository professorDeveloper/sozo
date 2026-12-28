// The part of a volume swipe that the system cannot take.
//
// MainActivity.setMusicVolume rounds to getStreamMaxVolume(STREAM_MUSIC) — 15
// steps on most phones, 7 on some — while the Dart side keeps a continuous
// _volume and draws a smooth overlay. So roughly a third of the swipe's travel
// produced no audible change at all while the overlay claimed otherwise. iOS
// drives an MPVolumeView slider with the raw float and has nothing to make up.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/presentation/pages/player_page.dart';

void main() {
  /// What the platform answers: the requested level rounded to one of [steps],
  /// which is exactly what `setStreamVolume` does with it.
  double applied(double wanted, int steps) =>
      (wanted * steps).round().clamp(0, steps) / steps;

  /// What the viewer actually hears: the step the system took, times the gain
  /// the player adds on top of it.
  double heard(double wanted, int steps, {double maxGain = 1.0}) {
    final level = applied(wanted, steps);
    return level * systemVolumeGain(wanted, level, maxGain: maxGain);
  }

  test(
    'a 0.37 swipe on a 15-step phone lands on step 6 and makes up the rest',
    () {
      // 0.37 * 15 = 5.55, so the system goes to 6 of 15 — 0.40, four percent
      // louder than asked. The player takes that back.
      expect(applied(0.37, 15), closeTo(6 / 15, 1e-9));
      expect(systemVolumeGain(0.37, 6 / 15), closeTo(0.925, 1e-9));
      expect(heard(0.37, 15), closeTo(0.37, 1e-9));
    },
  );

  test('libmpv has the headroom to be exact across the whole swipe', () {
    // Android plays through media_kit, whose maxVolume is 1.5 once the boost
    // is ready, so the correction can go either way and the product is the
    // level the overlay is showing.
    for (var i = 0; i <= 100; i++) {
      final wanted = i / 100;
      // Below half a step the system itself is silent and nothing inside the
      // player can lift it off zero.
      if (wanted < 1 / 30) continue;
      expect(
        heard(wanted, 15, maxGain: 1.5),
        closeTo(wanted, wanted * 0.01),
        reason: '$wanted',
      );
    }
  });

  test('a 7-step phone is the same arithmetic with coarser steps', () {
    for (var i = 0; i <= 100; i++) {
      final wanted = i / 100;
      if (wanted < 1 / 14) continue;
      expect(
        heard(wanted, 7, maxGain: 1.5),
        closeTo(wanted, wanted * 0.01),
        reason: '$wanted',
      );
    }
  });

  test('without headroom it only ever quietens, and never overshoots', () {
    // The native backends cap setVolume at 1.0, so the half of the error that
    // needs amplification stays. It must never make things WORSE than the
    // bare step, which is what today ships.
    for (var i = 0; i <= 100; i++) {
      final wanted = i / 100;
      final step = applied(wanted, 15);
      final out = heard(wanted, 15);
      expect(out, lessThanOrEqualTo(step + 1e-9), reason: '$wanted');
      expect(
        (out - wanted).abs(),
        lessThanOrEqualTo((step - wanted).abs() + 1e-9),
        reason: '$wanted',
      );
    }
  });

  test(
    'silence and a platform that reports nothing useful leave gain alone',
    () {
      // 1.0 is "no correction": a gain of 0 here would mute the film on a
      // platform that answers 0, and the overlay would disagree with the sound.
      expect(systemVolumeGain(0, 0), 1.0);
      expect(systemVolumeGain(0.5, 0), 1.0);
      expect(systemVolumeGain(0.5, -1), 1.0);
      expect(systemVolumeGain(0.5, double.nan), 1.0);
      expect(systemVolumeGain(0.5, double.infinity), 1.0);
    },
  );

  test('a platform that landed exactly where it was asked needs no gain', () {
    for (final wanted in [0.0, 0.17, 0.5, 0.83, 1.0]) {
      expect(systemVolumeGain(wanted, wanted), 1.0);
    }
  });

  test('a stale reply would attenuate by the size of the swipe itself', () {
    // Why only Android is corrected: SystemControls.swift moves the
    // MPVolumeView slider a run loop turn LATER and answers with
    // AVAudioSession.outputVolume as it was BEFORE the change. Swiping DOWN
    // from 0.8 to 0.2 would then read as a four-fold overshoot and turn the
    // player itself down to a quarter on top of the system going quiet. The
    // arithmetic is right; the input is not, which is what the
    // isAndroidPlatform guard in _setSystemVolume is for.
    expect(systemVolumeGain(0.2, 0.8), closeTo(0.25, 1e-9));
  });

  test('a maxGain below one cannot be used to amplify by accident', () {
    // c.maxVolume is 1.0 or 1.5; anything smaller is a bug elsewhere and must
    // not turn into a gain above unity here.
    expect(systemVolumeGain(0.5, 0.4, maxGain: 0.2), lessThanOrEqualTo(1.0));
  });
}
