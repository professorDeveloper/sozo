import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/system/platform_utils.dart';

/// The one audio session a phone has, shared with every other app on it.
///
/// This used to say that Android gives and takes audio focus by itself, and
/// did nothing there. That is only true of the ExoPlayer backend: the shipped
/// Android default is media_kit, whose controller reports
/// `handlesAudioFocus == false`, and Shorts, the hero trailer and the quiz
/// clips all build their controllers without asking for a particular engine.
/// So on the players that go through here, Android handled nothing — they
/// played straight over whatever music was going, survived an incoming call
/// and kept sounding after the headphones were pulled out.
abstract final class PhoneAudio {
  static const _channel = MethodChannel('soplay/player_system');

  /// Test-only override of the platform check, as `PlayerDock.debugOnPhone`
  /// overrides its own.
  @visibleForTesting
  static bool? debugOnPhone;

  static bool get _onPhone =>
      debugOnPhone ?? (isIosPlatform || isAndroidPlatform);

  /// Something here is about to be heard: other apps fall silent.
  static void take() => _say('requestAudioFocus');

  /// It is over: what was playing before may go on. Ignored while the player
  /// page is open, which gives the sound back itself.
  static void give() => _say('releaseAudio');

  static void _say(String method) {
    if (!_onPhone) return;
    unawaited(_channel.invokeMethod<Object?>(method).catchError((_) => null));
  }
}
