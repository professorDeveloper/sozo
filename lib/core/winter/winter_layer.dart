import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/core/season/fireworks.dart';
import 'package:soplay/core/theme/theme_controller.dart';

import 'snowfall.dart';

/// Winter mode's snow over the app's pages, and the New Year fireworks, but
/// never over what someone is watching or reading.
class WinterLayer extends StatefulWidget {
  const WinterLayer({
    super.key,
    required this.theme,
    required this.child,
    this.router,
    this.nav,
  });

  final ThemeController theme;
  final Widget child;

  /// The app's own unless a test says otherwise.
  final GoRouter? router;
  final NavController? nav;

  static const Set<String> quietPaths = {'/player', '/play', '/reader'};

  /// [shorts]: the Shorts tab is the one showing on the main page.
  static bool snowsOn(String path, {bool shorts = false}) =>
      !quietPaths.contains(path) && !(shorts && path == '/main');

  @override
  State<WinterLayer> createState() => _WinterLayerState();
}

class _WinterLayerState extends State<WinterLayer> {
  late final GoRouterDelegate _router =
      (widget.router ?? AppRouter.router).routerDelegate;
  late final NavController _nav = widget.nav ?? getIt<NavController>();
  late final Listenable _changes = Listenable.merge([
    widget.theme,
    _router,
    _nav.index,
  ]);
  bool _waiting = false;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_changed);
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  /// The router announces its first page while the tree below this one is still
  /// being built, when this widget can't be marked for rebuild.
  void _changed() {
    if (_waiting) return;
    _waiting = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _waiting = false;
        if (mounted) setState(() {});
      })
      ..ensureVisualUpdate();
  }

  /// Nothing being watched or read is on screen.
  bool get _clear {
    final matches = _router.currentConfiguration;
    // The page on top, pushed ones included; `uri` can stay on the page below
    // a pushed one.
    final path = matches.isEmpty ? '' : matches.last.matchedLocation;
    return WinterLayer.snowsOn(path, shorts: _nav.isActive(TabId.shorts)) &&
        WinterLayer.snowsOn(matches.uri.path);
  }

  @override
  Widget build(BuildContext context) => Fireworks(
    enabled: _clear,
    child: Snowfall(
      enabled: widget.theme.isWinter && widget.theme.hasSnow && _clear,
      child: widget.child,
    ),
  );
}
