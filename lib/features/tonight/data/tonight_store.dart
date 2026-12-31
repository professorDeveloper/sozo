import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';
import 'package:soplay/features/tonight/domain/tonight_picker.dart';

/// The two answers of the "What do we watch tonight?" page and the titles said
/// no to, per profile. Incognito keeps them until the app closes.
class TonightStore {
  TonightStore({DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const String settingsKey = 'tonight';

  /// "Start over" brings back this evening's titles, not last night's.
  static const Duration evening = Duration(hours: 12);

  static const int _mostPassed = 400;

  final DateTime Function() _now;
  final Map<String, Map<String, Object?>> _unwritten = {};

  TonightMood? get mood => TonightMood.fromName(_read()['mood'] as String?);

  TonightKind? get kind => TonightKind.fromName(_read()['kind'] as String?);

  Map<String, DateTime> get passed => {
    for (final MapEntry(:key, :value) in _passed().entries)
      key: DateTime.fromMillisecondsSinceEpoch(value),
  };

  Future<void> setMood(TonightMood? mood) => _write('mood', mood?.name);

  Future<void> setKind(TonightKind? kind) => _write('kind', kind?.name);

  Future<void> pass(String key) async {
    final now = _now().millisecondsSinceEpoch;
    final kept =
        (_passed()..[key] = now).entries
            .where((e) => now - e.value < TonightPicker.rest.inMilliseconds)
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    await _write('passed', Map.fromEntries(kept.take(_mostPassed)));
  }

  Future<void> forget(bool Function(String key, DateTime at) which) async {
    final passed = this.passed;
    final kept = {
      for (final MapEntry(:key, :value) in passed.entries)
        if (!which(key, value)) key: value.millisecondsSinceEpoch,
    };
    if (kept.length != passed.length) await _write('passed', kept);
  }

  Future<void> forgetTonight() {
    final since = _now().subtract(evening);
    return forget((_, at) => at.isAfter(since));
  }

  Map<String, int> _passed() {
    final raw = _read()['passed'];
    return {
      if (raw is Map)
        for (final MapEntry(:key, :value) in raw.entries)
          if (value is int) '$key': value,
    };
  }

  Box? get _box {
    try {
      return Hive.box(AppConstants.settingsBox);
    } catch (_) {
      return null;
    }
  }

  bool get _incognito =>
      getIt.isRegistered<HiveService>() && getIt<HiveService>().isIncognito;

  Map<String, Object?> _read() {
    final key = ProfileScope.key(settingsKey);
    final unwritten = _unwritten[key];
    if (unwritten != null && _incognito) return unwritten;
    final raw = _box?.get(key);
    return {
      if (raw is Map)
        for (final MapEntry(:key, :value) in raw.entries) '$key': value,
    };
  }

  Future<void> _write(String field, Object? value) async {
    final key = ProfileScope.key(settingsKey);
    final all = {..._read(), field: value};
    if (_incognito) {
      _unwritten[key] = all;
      return;
    }
    _unwritten.remove(key);
    try {
      await _box?.put(key, all);
    } catch (_) {}
  }
}
