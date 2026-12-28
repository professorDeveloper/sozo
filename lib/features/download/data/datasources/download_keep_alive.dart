import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';

/// Keeps an iPhone running while something downloads.
///
/// The transfers run in Dart there, and iOS suspends the app seconds after it
/// leaves the screen: every download stopped the moment somebody locked the
/// phone. The host asks the system for time and shows what [running] reports.
/// Android has a service of its own; elsewhere this does nothing.
class DownloadKeepAlive {
  @visibleForTesting
  static const MethodChannel channel = MethodChannel(
    'soplay/download_keepalive',
  );

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  final Map<String, DownloadItem> _live = {};

  /// Ids, not a count: a file that failed and is tried again is one file.
  final Set<String> _done = {};
  bool _on = false;

  /// [item] is under way, with [waiting] more behind it.
  void running(DownloadItem item, {required int waiting}) {
    if (!isSupported) return;
    _on = true;
    _live[item.id] = item;
    _done.remove(item.id);
    var done = _done.length.toDouble();
    for (final i in _live.values) {
      done += i.progress ?? 0;
    }
    final total = _done.length + _live.length + waiting;
    final fraction = (done / total).clamp(0.0, 1.0);
    _invoke('update', {
      'title': _live.values.first.title,
      'subtitle': [
        if (total > 1) '${(_done.length + 1).clamp(1, total)} / $total',
        '${(fraction * 100).floor()}%',
      ].join(' · '),
      'fraction': fraction,
    });
  }

  void stopped(String id) {
    if (_live.remove(id) != null) _done.add(id);
  }

  /// Lets the phone sleep once nothing is left. [more] while another file is
  /// about to start: the time cannot be asked for again from the background.
  void settle({required bool more}) {
    if (!_on || more || _live.isNotEmpty) return;
    _on = false;
    _done.clear();
    _invoke('end');
  }

  Future<void> _invoke(String method, [Map<String, Object>? args]) async {
    try {
      await channel.invokeMethod<void>(method, args);
    } on PlatformException catch (e) {
      debugPrint('[downloads] keep-alive $method: ${e.message}');
    } on MissingPluginException {
      // An older host.
    }
  }
}
