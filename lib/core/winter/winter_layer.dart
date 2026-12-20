import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/core/theme/theme_controller.dart';

import 'snowfall.dart';

/// Winter mode's snow over the app's pages, but never over what someone is
/// watching or reading.
class WinterLayer extends StatelessWidget {
  const WinterLayer({super.key, required this.theme, required this.child});

  final ThemeController theme;
  final Widget child;

  static const Set<String> quietPaths = {'/player', '/play', '/reader'};

  /// [shorts]: the Shorts tab is the one showing on the main page.
  static bool snowsOn(String path, {bool shorts = false}) =>
      !quietPaths.contains(path) && !(shorts && path == '/main');

  @override
  Widget build(BuildContext context) {
    final router = AppRouter.router.routerDelegate;
    final nav = getIt<NavController>();
    return ListenableBuilder(
      listenable: Listenable.merge([theme, router, nav.index]),
      child: child,
      builder: (context, child) {
        final matches = router.currentConfiguration;
        // The page on top, pushed ones included; `uri` can stay on the page
        // below a pushed one.
        final path = matches.isEmpty ? '' : matches.last.matchedLocation;
        return Snowfall(
          enabled:
              theme.isWinter &&
              theme.hasSnow &&
              snowsOn(path, shorts: nav.isActive(TabId.shorts)) &&
              snowsOn(matches.uri.path),
          child: child!,
        );
      },
    );
  }
}
