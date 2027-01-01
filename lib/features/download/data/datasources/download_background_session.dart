import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// One file the system is asked to fetch.
@immutable
class BackgroundFile {
  const BackgroundFile({
    required this.url,
    required this.path,
    this.headers = const {},
    this.from,
    this.length,
  });

  final String url;

  /// Where it lands, absolute. Never the final name: see
  /// `DownloadLayout.awayOf`.
  final String path;

  final Map<String, String> headers;

  /// The bytes wanted. Both null for the whole file.
  final int? from;
  final int? length;

  Map<String, Object?> toMap() => {
    // Percent-encoded the way dart:io sends it; `URL(string:)` refuses the
    // rest before iOS 17.
    'url': Uri.tryParse(url)?.toString() ?? url,
    'path': path,
    'headers': headers,
    'from': from,
    'length': length,
  };
}

/// Downloads by what became of them: every file there, some still missing, or
/// still being fetched (with how many files each has).
typedef TakenBack = ({
  List<String> done,
  List<String> left,
  Map<String, int> kept,
});

/// Downloads on an iPhone while the app cannot run them itself.
///
/// On screen the transfers run in Dart: quicker over hundreds of small
/// segments, and every answer is checked as it arrives. iOS suspends the app
/// soon after it is left, so what remains then goes to a background
/// `URLSession`, which carries on with the phone locked or the app closed, and
/// is taken back on return. There is one owner at a time: Dart has stopped
/// before the list is given, and the system has stopped before Dart goes on.
class DownloadBackgroundSession with WidgetsBindingObserver {
  @visibleForTesting
  static const MethodChannel channel = MethodChannel(
    'soplay/background_downloads',
  );

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  void Function()? _onLeaving;
  void Function()? _onGone;
  void Function()? _onReturned;
  AppLifecycleState? _state;

  /// [onLeaving] comes while the app still counts as in front: transfers
  /// started later than that run when the system likes, usually on Wi-Fi and
  /// power. [onGone] follows once it is off the screen. [onFinished] is told in
  /// the background that a download has nothing left to fetch, and has the app
  /// kept awake until it completes.
  void listen({
    required void Function() onLeaving,
    required void Function() onGone,
    required void Function() onReturned,
    required Future<void> Function() onFinished,
  }) {
    if (!isSupported) return;
    _onLeaving = onLeaving;
    _onGone = onGone;
    _onReturned = onReturned;
    _state = WidgetsBinding.instance.lifecycleState;
    WidgetsBinding.instance.addObserver(this);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'finished') await onFinished();
    });
  }

  void dispose() {
    if (_onLeaving == null) return;
    WidgetsBinding.instance.removeObserver(this);
    channel.setMethodCallHandler(null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final before = _state;
    _state = state;
    switch (state) {
      // Both are passed through on the way back as well.
      case AppLifecycleState.inactive:
        if (before == AppLifecycleState.resumed) _onLeaving?.call();
      case AppLifecycleState.hidden:
        if (before != AppLifecycleState.paused) _onGone?.call();
      case AppLifecycleState.resumed:
        _onReturned?.call();
      case AppLifecycleState.paused || AppLifecycleState.detached:
        break;
    }
  }

  /// Whether the system started the app in the background, for events of its
  /// own, rather than somebody opening it.
  Future<bool> isAway() async => await _invoke<bool>('isAway') ?? false;

  /// Hands download [id] over. False when the system would not have it, and
  /// then nothing was started.
  ///
  /// [oneByOne] for pieces of one file: hosts of single files often allow one
  /// connection, and what is fetched in order is never wasted.
  Future<bool> start({
    required String id,
    required List<BackgroundFile> files,
    required bool wifiOnly,
    required bool oneByOne,
    required int expectedBytes,
  }) async =>
      await _invoke<bool>('start', {
        'id': id,
        'files': [for (final f in files) f.toMap()],
        'wifiOnly': wifiOnly,
        'oneByOne': oneByOne,
        'expectedBytes': expectedBytes,
      }) ??
      false;

  /// Stops the system and says what it got. With [finishedOnly], downloads it
  /// is still working on are left to it.
  Future<TakenBack> take({bool finishedOnly = false}) async {
    final raw = await _invoke<Map<Object?, Object?>>('take', {
      'finishedOnly': finishedOnly,
    });
    List<String> ids(String key) => [
      for (final id in raw?[key] as List? ?? const []) '$id',
    ];
    return (
      done: ids('done'),
      left: ids('left'),
      kept: {
        for (final e in (raw?['kept'] as Map? ?? const {}).entries)
          '${e.key}': (e.value as num).toInt(),
      },
    );
  }

  /// Stops download [id] and forgets it. The files it got stay where they are.
  Future<void> cancel(String id) => _invoke<void>('cancel', {'id': id});

  Future<void> cancelAll() => _invoke<void>('cancelAll');

  /// Free bytes on the iPhone, counting what the system would clear away for a
  /// download. Null when it does not say.
  ///
  /// To decide with, not to show: the privacy manifest declares no more.
  Future<int?> freeBytes() => _invoke<int>('freeBytes');

  Future<T?> _invoke<T>(String method, [Map<String, Object?>? args]) async {
    if (!isSupported) return null;
    try {
      // A host that never answers must not leave the queue waiting on it.
      return await channel
          .invokeMethod<T>(method, args)
          .timeout(const Duration(seconds: 15));
    } on PlatformException catch (e) {
      debugPrint('[downloads] background $method: ${e.message}');
    } on MissingPluginException {
      // An older host.
    } on TimeoutException {
      debugPrint('[downloads] background $method: no answer');
    }
    return null;
  }
}
