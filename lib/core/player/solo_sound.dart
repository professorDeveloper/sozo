import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:soplay/core/player/phone_audio.dart';
import 'package:soplay/core/player/player_dock.dart';

/// One video speaks at a time on a phone.
///
/// The corner player goes on while the rest of the app is used, and some of
/// that app makes sound of its own: Shorts, the quiz clips. Whoever starts
/// playing says so here, and whoever was playing before is paused.
class SoloSound {
  SoloSound._();

  static Object? _speaker;
  static VoidCallback? _hush;

  /// [speaker] has started to play; [hush] is how it is paused when another
  /// one starts. [engineTakesFocus]: its engine asks for the phone's sound
  /// itself, and a second request from us would take it away again.
  static void take(
    Object speaker,
    VoidCallback hush, {
    bool engineTakesFocus = false,
  }) {
    if (!engineTakesFocus) PhoneAudio.take();
    if (!PlayerDock.onPhone) return;
    final before = identical(_speaker, speaker) ? null : _hush;
    _speaker = speaker;
    _hush = hush;
    if (before == null) return;
    // A Short starts from its own build, where nothing else may be rebuilt.
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      scheduler.addPostFrameCallback((_) => before());
    } else {
      before();
    }
  }

  /// From [speaker]'s dispose.
  static void release(Object speaker) {
    if (!identical(_speaker, speaker)) return;
    _speaker = null;
    _hush = null;
    PhoneAudio.give();
  }

  @visibleForTesting
  static void debugReset() {
    _speaker = null;
    _hush = null;
  }
}
