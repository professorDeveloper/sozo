import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/glass/glass_power.dart';
import 'package:soplay/core/glass/glass_sense.dart';
import 'package:soplay/core/glass/native_glass.dart';
import 'package:soplay/features/profiles/presentation/widgets/profile_gate.dart';
import 'package:soplay/core/localization/borrowed_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/localization/app_language.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/features/detail/presentation/widgets/player_dock_host.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/app_lock/presentation/widgets/app_lock_overlay.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/notifications/presentation/notification_routing.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/features/sources/domain/source_check_service.dart';
import 'package:soplay/features/tracker/data/release_watch.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';

import 'core/di/injection.dart';
import 'core/router/app_router.dart';
import 'core/system/desktop_window.dart';
import 'core/system/reduce_motion.dart';
import 'core/theme/app_colors.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_controller.dart';
import 'core/widgets/connection_pill.dart';
import 'core/winter/winter_layer.dart';
import 'features/auth/presentation/bloc/auth_bloc.dart';
import 'features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/achievements/presentation/widgets/achievement_celebration_host.dart';
import 'package:soplay/features/home_widget/home_widget_sync.dart';
import 'package:soplay/core/storage/hive_service.dart';

/// Desktop scroll behaviour: adds mouse + trackpad + stylus as drag devices so
/// touch-oriented scrollables (PageView, horizontal ListViews) can be dragged
/// with a pointer, and keeps a visible scrollbar.
class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  final ThemeController _theme = getIt<ThemeController>();

  @override
  void initState() {
    super.initState();
    _theme.addListener(_onThemeChanged);
    if (isDesktopPlatform) DesktopInput.watch();
    getIt<NotificationService>().onTap = _handlePushTap;
    // After the first frame, because `context.locale` reads an inherited widget
    // and initState is too early to depend on one.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) AppLanguage.syncFromDevice(context);
      // The translations exist from here on: name the notification channels
      // in the user's language, and hand the same words to the background
      // check, which has no translations of its own.
      getIt<NotificationService>().refreshChannels();
      getIt<ReleaseWatch>().writeSnapshot();
      getIt<HomeWidgetSync>().start();
    });
    // Desktop: hide the custom title-bar strip on the immersive full-bleed
    // routes (player / reader) by watching the router itself — reliable
    // regardless of a page's initState timing.
    if (isDesktopPlatform) {
      AppRouter.router.routerDelegate.addListener(_syncImmersive);
      _syncImmersive();
    }
  }

  /// Set [DesktopWindow.immersive] from the current top-of-stack route.
  void _syncImmersive() {
    try {
      final path =
          AppRouter.router.routerDelegate.currentConfiguration.uri.path;
      DesktopWindow.immersive.value = path == '/player' || path == '/reader';
    } catch (_) {}
  }

  @override
  void dispose() {
    _theme.removeListener(_onThemeChanged);
    if (isDesktopPlatform) {
      AppRouter.router.routerDelegate.removeListener(_syncImmersive);
    }
    getIt<NotificationService>().onTap = null;
    super.dispose();
  }

  /// Repaint the entire app in the newly chosen colours, without a restart and
  /// without losing a single route, scroll offset or piece of widget state.
  ///
  /// Two things have to happen, and neither one covers the other:
  ///
  ///   * `setState` re-reads [AppTheme.dark], so every Material component
  ///     default (buttons, inputs, tab indicators, dialogs) picks up the new
  ///     palette through `Theme.of`,
  ///   * [_rebuildEverything] marks the rest of the tree dirty, because the
  ///     ~1900 direct `AppColors.*` reads are plain static getters — they have
  ///     no `InheritedWidget` to notify them, so nothing else would ever tell
  ///     those widgets that their colours moved.
  void _onThemeChanged() {
    if (!mounted) return;
    setState(() {});
    _rebuildEverything();
  }

  /// Mark every element below this one for rebuild.
  ///
  /// `markNeedsBuild` works on the *element*, so it reaches widgets a normal
  /// parent rebuild would skip — including `const` ones, which is most of this
  /// app's leaf UI.
  ///
  /// Guarded on the scheduler phase: a notification that arrives mid-build
  /// (a theme set from inside a `build`, which nothing does today but is cheap
  /// to be safe about) would otherwise assert. In that case it is deferred by
  /// one frame instead.
  void _rebuildEverything() {
    void markDirty(Element element) {
      element.markNeedsBuild();
      element.visitChildren(markDirty);
    }

    void run() {
      if (!mounted) return;
      (context as Element).visitChildren(markDirty);
    }

    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => run());
    } else {
      run();
    }
  }

  void _handlePushTap(Map<String, dynamic> data) => openNotification(data);

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<AuthBloc>.value(value: getIt<AuthBloc>()),
        BlocProvider<HomeBloc>(create: (_) => getIt<HomeBloc>()),
        BlocProvider<SearchBloc>(create: (_) => getIt<SearchBloc>()),
        BlocProvider<ProviderBloc>(
          create: (_) => getIt<ProviderBloc>()..add(const ProviderLoad()),
        ),
      ],
      child: BlocListener<ProviderBloc, ProviderState>(
        listenWhen: (prev, next) =>
            prev is! ProviderLoaded && next is ProviderLoaded,
        listener: (context, _) => _scheduleSourceSweep(context),
        child: MaterialApp.router(
          title: 'app_name'.tr(),
          debugShowCheckedModeBanner: false,
          // The colour the OS paints behind the app — the task-switcher card and
          // the gap before the first frame. Left at its default it is the theme's
          // primary, so an accent change would otherwise leave a red card behind
          // a blue app.
          color: AppColors.background,
          theme: AppTheme.dark,
          darkTheme: AppTheme.dark,
          themeMode: ThemeMode.dark,
          // Desktop: let horizontal rows / carousels / the Shorts feed be dragged
          // with a mouse & trackpad. Mobile keeps Flutter's default behaviour.
          scrollBehavior: isDesktopPlatform
              ? const _DesktopScrollBehavior()
              : null,
          routerConfig: AppRouter.router,
          // Desktop: a custom frameless title bar + Esc-to-dismiss (closes the
          // topmost dialog/sheet, else pops the page). Mobile returns the child
          // unchanged.
          builder: (context, child) {
            // The app lock covers the router rather than being a route in it:
            // a deep link or a push tap navigates underneath and is simply
            // revealed on unlock, and relocking on return from the background
            // keeps the whole navigation stack — a redirect would have thrown
            // away the pages below, and the `extra` arguments pages like the
            // player are opened with.
            final page = child ?? const SizedBox.shrink();
            // Not on a TV: its box is the weakest thing the app runs on.
            final routed = ConnectionPill(
              child: isTvPlatform
                  ? page
                  : WinterLayer(theme: _theme, child: page),
            );
            // What every glass under it reads: whether an Android phone can
            // spend the refraction, and whether an iPhone asks for Reduce
            // Transparency. Both answer nothing elsewhere.
            final glass = GlassPower(
              child: GlassSense(
                // Asked at launch so no page has to swap its bar's glass
                // from the shader to the system's material while it is
                // being looked at. Inside GlassSense, which Reduce
                // Transparency is read from live.
                child: NativeGlassProbe(
                  child: AppLockOverlay(
                    child: ProfileGate(
                      child: AchievementCelebrationHost(
                        // Desktop: the corner player lives here, above the
                        // Navigator, so it keeps playing while pages change
                        // under it. Inside the lock, which covers it too; below
                        // the title bar, so its corners are the content area's.
                        child: PlayerDock.supported
                            ? PlayerDockHost(child: routed)
                            : routed,
                      ),
                    ),
                  ),
                ),
              ),
            );
            final app = ReduceMotionScope(child: glass);
            // Android TV: Flutter's default shortcut map activates the focused
            // widget on enter/space, but a remote's OK button arrives as
            // DPAD_CENTER (LogicalKeyboardKey.select) and a game controller's as
            // gameButtonA. Without these two bindings the D-pad can move focus
            // but can never press anything. Additive + TV-gated: phone and
            // desktop fall through to the paths below unchanged.
            if (isTvPlatform) return TvShortcuts(child: app);
            if (!isDesktopPlatform) return app;
            final shell = Column(
              children: [
                const WindowTitleBar(),
                Expanded(child: app),
              ],
            );
            return CallbackShortcuts(
              bindings: {
                // Dismiss the topmost route on the real Navigator — a dialog/sheet
                // if one is open, otherwise the page. (GoRouter.pop() ignores
                // imperative overlays and would pop the page under a dialog.)
                const SingleActivator(LogicalKeyboardKey.escape):
                    AppRouter.dismissTopmost,
              },
              // The mouse's back button does what Escape does.
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (event) {
                  if (event.kind == PointerDeviceKind.mouse &&
                      event.buttons & kBackMouseButton != 0) {
                    AppRouter.dismissTopmost();
                  }
                },
                child: Focus(autofocus: true, child: shell),
              ),
            );
          },
          // First: Cantonese and Kurdish are the locales Flutter itself does
          // not ship, and these delegates claim nothing else. See
          // [kBorrowedLocalizationsDelegates].
          localizationsDelegates: [
            ...kBorrowedLocalizationsDelegates,
            ...context.localizationDelegates,
          ],
          supportedLocales: context.supportedLocales,
          locale: context.locale,
        ),
      ),
    );
  }

  /// Keeps what this phone knows about its sources fresh, a few at a time —
  /// with hundreds installed, nobody runs a full check often enough.
  void _scheduleSourceSweep(BuildContext context) {
    final bloc = context.read<ProviderBloc>();
    // A widget tap opens a title on its own source, as Home would; this is
    // the first place below the provider bloc to hand the widget that.
    getIt<HomeWidgetSync>()
      ..selectSource = ((id) => bloc.add(ProviderSelect(id)))
      ..currentSource = () {
        final state = bloc.state;
        return state is ProviderLoaded
            ? state.currentProviderId
            : getIt<HiveService>().getCurrentProvider();
      };
    if (!getIt.isRegistered<SourceCheckService>()) return;
    getIt<SourceCheckService>().scheduleSweep(() {
      final state = bloc.state;
      if (state is! ProviderLoaded) return const [];
      return [
        for (final p in state.providers)
          if (state.isUsable(p) && !Catalogue.isId(p.id)) p.id,
      ];
    });
  }
}
