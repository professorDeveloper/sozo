import 'dart:async';

import 'package:flutter/services.dart';
import 'package:soplay/core/system/platform_utils.dart';

/// The iPhone's one audio session, shared with every other app on it. Android
/// gives and takes audio focus by itself.
abstract final class PhoneAudio {
  static const _channel = MethodChannel('soplay/player_system');

  /// Something here is about to be heard: other apps fall silent.
  static void take() => _say('requestAudioFocus');

  /// It is over: what was playing before may go on. Ignored while the player
  /// page is open, which gives the sound back itself.
  static void give() => _say('releaseAudio');

  static void _say(String method) {
    if (!isIosPlatform) return;
    unawaited(_channel.invokeMethod<Object?>(method).catchError((_) => null));
  }
}
