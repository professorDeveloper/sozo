import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/network/connection_watch.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/winter/winter_layer.dart';

/// Says "No internet" over the app's pages while there is none, and "Back
/// online" once when it returns. Touches pass through it.
///
/// It sits at the top, in the gap between the status bar and the page's
/// title: the bottom belongs to the tab bar, the snack bars and the player.
class ConnectionPill extends StatefulWidget {
  const ConnectionPill({
    super.key,
    required this.child,
    this.watch,
    this.router,
  });

  final Widget child;

  /// Both are the app's own unless a test brings others.
  final ConnectionWatch? watch;
  final GoRouter? router;

  /// Never over what is being watched or read, nor over a page that says the
  /// same itself.
  static bool showsOn(String path, {bool shorts = false}) =>
      WinterLayer.snowsOn(path, shorts: shorts) &&
      path != '/splash' &&
      path != '/no-internet';

  @override
  State<ConnectionPill> createState() => _ConnectionPillState();
}

class _ConnectionPillState extends State<ConnectionPill> {
  late final ConnectionWatch _watch = widget.watch ?? ConnectionWatch();
  late final GoRouter _router = widget.router ?? AppRouter.router;
  final NavController _nav = getIt<NavController>();

  @override
  void dispose() {
    if (widget.watch == null) _watch.dispose();
    super.dispose();
  }

  bool get _quiet {
    final matches = _router.routerDelegate.currentConfiguration;
    if (matches.isEmpty) return true;
    final shorts = _nav.isActive(TabId.shorts);
    return !ConnectionPill.showsOn(
          matches.last.matchedLocation,
          shorts: shorts,
        ) ||
        !ConnectionPill.showsOn(matches.uri.path);
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).top;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          // Under a notch the title starts well below the safe area's edge,
          // and the pill fits above it; a short status bar has no such room.
          top: inset >= 40 ? inset - 6 : math.max(inset, 6),
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                _watch,
                _router.routerDelegate,
                _nav.index,
              ]),
              builder: (context, _) {
                final notice = _quiet ? ConnectionNotice.none : _watch.value;
                return Center(
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 220),
                    child: notice == ConnectionNotice.none
                        ? const SizedBox.shrink()
                        : _Pill(
                            key: ValueKey(notice),
                            offline: notice == ConnectionNotice.offline,
                          ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({super.key, required this.offline});

  final bool offline;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          height: 24,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          decoration: BoxDecoration(
            color: AppColors.surfaceVariant,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                offline ? Icons.wifi_off_rounded : Icons.wifi_rounded,
                size: 13,
                color: offline ? AppColors.error : AppColors.success,
              ),
              const SizedBox(width: 6),
              Text(
                offline
                    ? 'general.no_internet'.tr()
                    : 'general.back_online'.tr(),
                textScaler: TextScaler.noScaling,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
