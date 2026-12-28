import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';

/// No connection of any kind. An empty answer is not taken as offline.
bool isOffline(List<ConnectivityResult> kinds) =>
    kinds.isNotEmpty && kinds.every((k) => k == ConnectivityResult.none);

/// What there is to say about the connection.
enum ConnectionNotice { none, offline, back }

/// Turns what the system reports about the network into something worth
/// saying. A lift, a tunnel or a phone moving from Wi-Fi to mobile data
/// reports "none" for a moment, and the reports come in bursts; only a state
/// that lasts is announced, and "back" only to somebody who was told it went.
class ConnectionWatch extends ValueNotifier<ConnectionNotice> {
  ConnectionWatch({
    Stream<List<ConnectivityResult>>? changes,
    Future<List<ConnectivityResult>> Function()? check,
  }) : _check = check ?? Connectivity().checkConnectivity,
       super(ConnectionNotice.none) {
    _changes = (changes ?? Connectivity().onConnectivityChanged).listen(
      _onKinds,
      onError: (Object _) {},
    );
    _lifecycle = AppLifecycleListener(onHide: _onHide, onShow: _ask);
    _ask();
  }

  /// How long the network has to be gone before it is said.
  static const Duration dropPatience = Duration(milliseconds: 2500);

  /// And how long it has to hold before it is called back.
  static const Duration returnPatience = Duration(milliseconds: 1000);

  static const Duration backShown = Duration(milliseconds: 2500);

  final Future<List<ConnectivityResult>> Function() _check;
  late final StreamSubscription<List<ConnectivityResult>> _changes;
  late final AppLifecycleListener _lifecycle;

  bool? _pending;
  Timer? _settle;
  Timer? _hide;
  bool _hidden = false;
  bool _disposed = false;

  bool get _saidOffline => value == ConnectionNotice.offline;

  void _onKinds(List<ConnectivityResult> kinds) {
    // Changes that arrive while the app is away are read again on the way in.
    if (_disposed || _hidden || kinds.isEmpty) return;
    final offline = isOffline(kinds);
    if (offline == _saidOffline) {
      _settle?.cancel();
      _pending = null;
      return;
    }
    if (_pending == offline) return;
    _settle?.cancel();
    _pending = offline;
    _settle = Timer(
      offline ? dropPatience : returnPatience,
      () => _confirm(offline),
    );
  }

  /// Asks once more before saying it: the last report can be stale.
  Future<void> _confirm(bool offline) async {
    final kinds = await _read();
    if (_disposed || _pending != offline) return;
    _pending = null;
    if (kinds != null && isOffline(kinds) != offline) return;
    _hide?.cancel();
    if (offline) {
      value = ConnectionNotice.offline;
    } else {
      value = ConnectionNotice.back;
      _hide = Timer(backShown, () => value = ConnectionNotice.none);
    }
  }

  Future<List<ConnectivityResult>?> _read() async {
    try {
      return await _check();
    } catch (_) {
      return null;
    }
  }

  void _onHide() {
    _hidden = true;
    _settle?.cancel();
    _pending = null;
  }

  Future<void> _ask() async {
    _hidden = false;
    final kinds = await _read();
    if (kinds != null) _onKinds(kinds);
  }

  @override
  void dispose() {
    _disposed = true;
    _settle?.cancel();
    _hide?.cancel();
    _changes.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}
