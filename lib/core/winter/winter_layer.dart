import 'package:flutter/material.dart';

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

  static bool snowsOn(String path) => !quietPaths.contains(path);

  @override
  Widget build(BuildContext context) {
    final router = AppRouter.router.routerDelegate;
    return ListenableBuilder(
      listenable: Listenable.merge([theme, router]),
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
              snowsOn(path) &&
              snowsOn(matches.uri.path),
          child: child!,
        );
      },
    );
  }
}
