import 'dart:async';
import '../widgets/scroll_compact_navigation.dart';
import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
// Narrow on purpose: the package exports its own `BlurStyle`, which shadows
// Flutter's and broke the capsule's shadow at a distance from this line.
import 'package:adaptive_platform_ui/adaptive_platform_ui.dart'
    show AdaptiveNavigationDestination, IOS26NativeTabBar, PlatformInfo;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:soplay/core/deeplink/deeplink_opt_in.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/player/dock_floor.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/nav_prefs.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/app_updater/presentation/services/update_checker.dart';
import 'package:soplay/core/system/startup_prompts.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_event.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_state.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_state.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';
import 'package:soplay/features/watch_party/presentation/party_entry.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../../../core/navigation/app_tab.dart';
import '../../../../core/navigation/nav_controller.dart';
import 'package:soplay/core/glass/reducible_blur.dart';

/// Addressed by name, never through `ShowcaseView.get()`: that returns the most recently
/// registered instance, so opening a detail page — which registers its own private scope —
/// silently rebound this page's showcases to it. When the detail page went away it took the
/// scope with it and the nav capsule threw on its next rebuild.
const String _showcaseScope = 'main-nav';

class MainPage extends StatefulWidget {
  const MainPage({super.key});

  @override
  State<MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<MainPage> with WidgetsBindingObserver {
  final GlobalKey _shortsRefreshShowcaseKey = GlobalKey();
  final _navigationScroll = NavigationScrollState();
  int _index = 0;
  int _shortsRefreshTick = 0;
  List<TabId> _visibleTabs = const [];
  late final NavController _navController;
  late final HiveService _hiveService;
  String? _lastProviderId;
  bool _shortsShowcaseStarted = false;

  // ---- Android TV shell state (unused on phone/desktop) ----
  /// Scope owning the rail's buttons. `requestFocus()` on it restores the rail
  /// item the D-pad last sat on, which is how BACK returns from the content.
  final FocusScopeNode _tvRailScope = FocusScopeNode(debugLabel: 'tvRail');

  /// One scope per tab so switching away and back restores the exact widget the
  /// D-pad was on, instead of dumping focus at the top of the page.
  final Map<TabId, FocusScopeNode> _tvTabScopes = {};

  /// True while focus sits inside the tab body rather than on the rail. Drives
  /// [PopScope.canPop] so BACK means "leave the content" before it means "go
  /// Home", and only then "exit the app".
  bool _tvContentFocused = false;

  FocusScopeNode _tvScopeFor(TabId id) => _tvTabScopes.putIfAbsent(
    id,
    () => FocusScopeNode(debugLabel: 'tvTab.${id.name}'),
  );

  int get _shortsIndex => _visibleTabs.indexOf(TabId.shorts); // -1 if hidden
  int get _homeIndex {
    final i = _visibleTabs.indexOf(TabId.home);
    return i < 0 ? 0 : i;
  }

  @override
  void initState() {
    super.initState();
    _navController = getIt<NavController>();
    _hiveService = getIt<HiveService>();
    // The source can also change without ProviderBloc ever hearing: a Short
    // and a deep link both carry one and write it straight to storage, because
    // ProviderBloc is a factory and they have no live instance to tell. The
    // listener below reloads the shell for those too — otherwise Home kept the
    // old source's rows and Search kept the old source's genre grid, whose
    // tiles then browsed the NEW source with the OLD source's slugs.
    _hiveService.currentProviderChanged.addListener(_onProviderStored);
    // Reflect the persisted nav-style preference into the shared notifier the
    // nav listens to (so it renders correctly on first frame).
    NavPrefs.navStyle.value = _hiveService.navStyle;
    NavPrefs.compactOnScroll.value = _hiveService.compactNavOnScroll;
    // TV runs a fixed tab set — the customizer is drag-driven and hidden there,
    // and the persisted mobile order is left completely untouched (never read,
    // never written) so a user's phone bar survives round-tripping.
    _visibleTabs = isTvPlatform
        ? List.of(kTvTabs)
        : sanitizeTabOrder(_hiveService.tabOrder);
    NavPrefs.tabOrder.value = _hiveService.tabOrder;
    NavPrefs.tabOrder.addListener(_onTabSetChange);
    _navController.tabIndexResolver = (id) => _visibleTabs.indexOf(id);
    _navController.index.addListener(_onNavChange);
    WidgetsBinding.instance.addObserver(this);
    ShowcaseView.register(
      scope: _showcaseScope,
      blurValue: 1.5,
      overlayColor: Colors.black,
      overlayOpacity: 0.76,
      onFinish: _markShortsShowcaseSeen,
      onDismiss: (_) => _markShortsShowcaseSeen(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(openPendingParty(GoRouter.of(context)));
      if (!isDesktopPlatform) {
        // An update is never held back — only queued, so nothing stacks on it.
        StartupPrompts.run(
          () => getIt<UpdateChecker>().run(context),
          always: true,
        );
        // The deeplink opt-in walks the user into the Android "open by default"
        // settings screen, which does not exist on leanback — skip on TV.
        if (!isTvPlatform) {
          StartupPrompts.run(() => DeeplinkOptIn.maybePrompt(context));
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed && mounted && !isDesktopPlatform) {
      StartupPrompts.run(
        () => getIt<UpdateChecker>().run(context),
        always: true,
      );
    }
  }

  void _onNavChange() {
    _navigationScroll.expand();
    setState(() => _index = _navController.index.value);
    _maybeShowShortsRefreshTip();
  }

  // The user changed the tab set in Settings → Appearance. Keep the SAME tab
  // selected if it survived; otherwise fall back to Home.
  void _onTabSetChange() {
    // TV's tab set is fixed; ignore customizer writes that reach us anyway.
    if (isTvPlatform) return;
    final currentId = (_index >= 0 && _index < _visibleTabs.length)
        ? _visibleTabs[_index]
        : TabId.home;
    final next = sanitizeTabOrder(NavPrefs.tabOrder.value);
    setState(() {
      _visibleTabs = next;
      final keep = next.indexOf(currentId);
      _index = keep >= 0 ? keep : _homeIndex;
    });
    _navController.goTo(_index);
  }

  @override
  void dispose() {
    _navigationScroll.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _navController.index.removeListener(_onNavChange);
    NavPrefs.tabOrder.removeListener(_onTabSetChange);
    ShowcaseView.getNamed(_showcaseScope).unregister();
    _tvRailScope.dispose();
    _hiveService.currentProviderChanged.removeListener(_onProviderStored);
    for (final n in _tvTabScopes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// The source changed underneath us, outside [ProviderBloc].
  void _onProviderStored() {
    if (!mounted) return;
    final newId = _hiveService.currentProviderChanged.value;
    if (newId.isEmpty) return;
    _reconcileHome(newId);
  }

  void _onProviderStateChange(BuildContext context, ProviderState state) {
    if (state is! ProviderLoaded) return;
    _reconcileHome(state.currentProviderId);
  }

  /// Make Home agree with the source that is actually selected.
  ///
  /// This replaces two rules that each tracked the source by remembering the
  /// last id they were told about, and each got it wrong in a different way.
  ///
  /// **Home came up empty on a cold start.** `HomePage.initState` fires a load
  /// the moment the shell mounts, which is before `ProviderBloc` has resolved
  /// which source is current — so the repository asked with no provider and got
  /// nothing back. The guard here then saw a load already in flight and
  /// declined to start another, so the empty answer stood until somebody pulled
  /// to refresh. Every first launch looked like the app had nothing in it.
  ///
  /// **And coming back from Manga showed Watch's old source.** The last-id
  /// rules compare the incoming id against what they were last TOLD, not
  /// against what Home is actually showing — so returning to a mode whose
  /// source had not changed since the shell last heard about it was a no-op,
  /// and the rows on screen stayed the ones from before the trip.
  ///
  /// So neither of those is tracked any more. `HomeLoaded` carries the provider
  /// its rows came from, which is the only fact that cannot drift: if it is not
  /// the current source, Home is stale and reloads, whatever route got it
  /// there. A load already in flight for the WRONG source is not a reason to
  /// skip — it is the reason to start the right one, and `HomeBloc`'s run token
  /// stops the stale one emitting over it.
  void _reconcileHome(String providerId) {
    if (!mounted || providerId.isEmpty) return;
    final changed = _lastProviderId != providerId;
    _lastProviderId = providerId;

    final homeState = context.read<HomeBloc>().state;
    final showing = homeState is HomeLoaded
        ? homeState.homeData.provider
        : null;
    if (showing == providerId) return;

    context.read<HomeBloc>().add(HomeLoad(silent: true));
    // Search keeps its own results and genres per source, and only needs
    // telling when the source genuinely moved — reloading it because Home was
    // stale would throw away a query somebody is in the middle of.
    if (changed) context.read<SearchBloc>().add(const SearchLoad());
  }

  void _onTabTap(int index) {
    setState(() => _index = index);
    _navController.goTo(index);
    _maybeShowShortsRefreshTip();
  }

  // The glass capsule has no per-tab double-tap, so re-tapping the already-active
  // Shorts tab refreshes the reel (the packaged bar fires onTabSelected on active
  // re-taps). Capture the "was already selected" state before _onTabTap mutates
  // _index.
  void _handleTabTap(int index) {
    _navigationScroll.expand();
    final reselected = index == _index;
    _onTabTap(index);
    if (reselected && _shortsIndex >= 0 && index == _shortsIndex) {
      _refreshShorts();
    }
  }

  void _refreshShorts() {
    if (_shortsIndex < 0 || _index != _shortsIndex) return;
    setState(() => _shortsRefreshTick++);
  }

  void _maybeShowShortsRefreshTip() {
    if (_shortsIndex < 0 ||
        _index != _shortsIndex ||
        _shortsShowcaseStarted ||
        _hiveService.hasSeenShortsRefreshShowcase) {
      return;
    }
    _shortsShowcaseStarted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void>.delayed(const Duration(milliseconds: 420), () {
        if (!mounted) return;
        if (_shortsIndex < 0 || _index != _shortsIndex) {
          _shortsShowcaseStarted = false;
          return;
        }
        ShowcaseView.getNamed(
          _showcaseScope,
        ).startShowCase([_shortsRefreshShowcaseKey]);
      });
    });
  }

  void _markShortsShowcaseSeen() {
    if (_hiveService.hasSeenShortsRefreshShowcase) return;
    unawaited(_hiveService.markShortsRefreshShowcaseSeen());
  }

  // ---------------------------------------------------------------- TV shell

  /// TV only. Gives every tab its own [FocusScope] and makes the inactive ones
  /// unfocusable.
  ///
  /// The `ExcludeFocus` is not optional: [IndexedStack] lays its hidden children
  /// out at full size and only skips PAINTING them, so their focus nodes stay
  /// registered at real screen coordinates. Without this the D-pad walks
  /// straight into an invisible tab and OK fires an unseen action.
  Widget _tvWrapTab(Widget page, TabId id, bool active) {
    if (!isTvPlatform) return page;
    return FocusScope(
      node: _tvScopeFor(id),
      child: ExcludeFocus(excluding: !active, child: page),
    );
  }

  /// Rail → content. Prefers the widget this tab was last on; falls back to the
  /// first focusable one.
  void _tvEnterContent() {
    if (_index < 0 || _index >= _visibleTabs.length) return;
    final scope = _tvScopeFor(_visibleTabs[_index]);
    final last = scope.focusedChild;
    if (last != null && last.canRequestFocus) {
      last.requestFocus();
      return;
    }
    scope.requestFocus();
    scope.nextFocus();
  }

  /// Focus-follows-selection on the rail: arrowing up/down switches the tab
  /// live. Cheap because [IndexedStack] keeps every tab mounted — this only
  /// changes which one is painted.
  void _tvFocusTab(int index) {
    if (index == _index) return;
    _onTabTap(index);
  }

  Widget _buildTvShell(List<Widget> tabs, List<AppTabDef> defs) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          // Content is inset by the rail's COLLAPSED width. The rail expands
          // over the top of it (see below), so gaining focus never reflows the
          // page underneath.
          Positioned.fill(
            left: _SozoNavRail.collapsedWidth,
            child: Focus(
              // Not focusable itself — it exists purely to observe whether
              // focus is anywhere inside the tab body, which BACK keys off.
              canRequestFocus: false,
              skipTraversal: true,
              onFocusChange: (inside) {
                if (_tvContentFocused == inside) return;
                setState(() => _tvContentFocused = inside);
              },
              child: IndexedStack(index: _index, children: tabs),
            ),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: _SozoNavRail(
              index: _index,
              items: defs,
              scope: _tvRailScope,
              onSelect: _tvFocusTab,
              onEnterContent: _tvEnterContent,
            ),
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- desktop shell

  /// Desktop's two shells: the side rail from [SozoWidth.expanded] upwards, the
  /// floating pill it has always had below that.
  ///
  /// The tier comes from `SozoWidth` rather than a number kept here, because a
  /// second set of breakpoints in a page is how two parts of the app end up
  /// disagreeing about what "wide" means. This is the same `expanded` tier the
  /// local placeholder was always meant to be replaced by.
  ///
  /// Same tabs, same [IndexedStack], same state — only where the navigation
  /// sits changes, so crossing the breakpoint by dragging the window edge never
  /// re-mounts a page or loses a scroll offset.
  ///
  /// The rail overlays the content and the content is inset by the rail's
  /// COLLAPSED width, exactly as on television: the rail widens on hover, and
  /// insetting by the expanded width instead would leave a permanent 232px of
  /// dead space, while reflowing on hover would shove the page sideways every
  /// time the pointer crossed it.
  Widget _buildDesktopShell(List<Widget> tabs, List<AppTabDef> defs) {
    final wide = SozoWidth.of(context).isExpanded;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          if (wide) ...[
            PositionedDirectional(
              start: _SozoNavRail.collapsedWidth,
              end: 0,
              top: 0,
              bottom: 0,
              child: IndexedStack(index: _index, children: tabs),
            ),
            PositionedDirectional(
              start: 0,
              top: 0,
              bottom: 0,
              child: _SozoNavRail(
                index: _index,
                items: defs,
                onSelect: _onTabTap,
              ),
            ),
          ] else ...[
            Positioned.fill(
              child: IndexedStack(index: _index, children: tabs),
            ),
            // Sozo-Desktop: floating bottom-center rounded pill nav
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: _SozoFloatingNav(
                  index: _index,
                  onTap: _onTabTap,
                  items: defs,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final defs = [for (final id in _visibleTabs) kTabRegistry[id]!];
    final tabs = <Widget>[
      for (var i = 0; i < defs.length; i++)
        KeyedSubtree(
          // Stable per-tab key so reordering the bar MOVES a page (keeping its
          // State) instead of rebuilding it at a new index — which was
          // re-mounting Home and re-firing its "Join Telegram" sheet.
          //
          // The language is part of the key because `easy_localization`'s
          // `.tr()` reads a singleton and registers no dependency, so changing
          // it marks nothing dirty. A row like
          // `SettingsNavTile(title: 'profile.downloads'.tr())` has its words
          // computed in its PARENT's build, and the parent does not re-run — so
          // switching from Cantonese to English left a Profile tab reading
          // "Downloads" and "Activity" beside 連接 and 來源, which have their
          // own builds and did re-run. Tearing the tab down and building it
          // again is what makes the whole page speak one language.
          //
          // Keyed here, below the Navigator, and not around the app: GoRouter
          // is a single long-lived instance holding a GlobalKey, and rebuilding
          // the Router around it puts that key in two live trees at once —
          // which asserts, immediately, on the first switch.
          key: ValueKey('${defs[i].id}:${context.locale.languageCode}'),
          // No-op off TV: returns the page widget unchanged.
          child: _tvWrapTab(
            defs[i].builder(
              TabBuildContext(
                isActive: _index == i,
                shortsRefreshTick: _shortsRefreshTick,
              ),
            ),
            defs[i].id,
            _index == i,
          ),
        ),
    ];

    // Hide the floating bottom nav while a keyboard is open (e.g. searching),
    // otherwise it rides up and floats over the keyboard.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final readableNav = MediaQuery.textScalerOf(context).scale(12) > 15.6;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: BlocListener<ProviderBloc, ProviderState>(
        listener: _onProviderStateChange,
        child: PopScope(
          // TV adds one step in front of the existing rule: BACK first leaves
          // the content for the rail, THEN goes Home, THEN exits. Phone and
          // desktop keep `_index == _homeIndex` exactly as before.
          canPop: isTvPlatform
              ? (!_tvContentFocused && _index == _homeIndex)
              : _index == _homeIndex,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (isTvPlatform && _tvContentFocused) {
              // Restores the rail's last-focused button (the active tab).
              _tvRailScope.requestFocus();
              return;
            }
            setState(() => _index = _homeIndex);
            _navController.goTo(_homeIndex);
          },
          child: isTvPlatform
              ? _buildTvShell(tabs, defs)
              // A tablet or unfolded foldable in landscape gets the rail.
              : isDesktopPlatform || SozoWidth.of(context).isExpanded
              ? _buildDesktopShell(tabs, defs)
              : Scaffold(
                  backgroundColor: AppColors.background,
                  extendBody: !readableNav,
                  bottomNavigationBar: readableNav && !keyboardOpen
                      ? DockFloor(
                          child: ReadableNavigationBar(
                            index: _index,
                            items: defs,
                            onTap: _handleTabTap,
                          ),
                        )
                      : null,
                  body: Stack(
                    children: [
                      // The tab body is OUTSIDE the nav-style listener so switching
                      // the nav style never re-mounts the tabs (that remount was
                      // re-triggering the Home "Join Telegram" sheet).
                      Positioned.fill(
                        child: NotificationListener<ScrollNotification>(
                          onNotification: (notification) {
                            if (!readableNav &&
                                !keyboardOpen &&
                                _index != _shortsIndex) {
                              _navigationScroll.onScroll(notification);
                            }
                            return false;
                          },
                          child: IndexedStack(index: _index, children: tabs),
                        ),
                      ),
                      if (!keyboardOpen && !readableNav)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: ListenableBuilder(
                            listenable: Listenable.merge([
                              _navigationScroll,
                              NavPrefs.navStyle,
                              NavPrefs.compactOnScroll,
                            ]),
                            builder: (context, child) => DockFloor(
                              child: ScrollCompactNavigation(
                                compact:
                                    _navigationScroll.value &&
                                    NavPrefs.compactOnScroll.value &&
                                    NavPrefs.navStyle.value !=
                                        NavPrefs.classic &&
                                    _index != _shortsIndex &&
                                    MediaQuery.sizeOf(context).width >=
                                        defs.length * 48 + 40,
                                expanded: child!,
                              ),
                            ),
                            child: ValueListenableBuilder<String>(
                              valueListenable: NavPrefs.navStyle,
                              builder: (context, style, _) {
                                // Classic: the original full-width frosted bar (keeps
                                // the per-tab Showcase + real double-tap-to-refresh).
                                if (style == NavPrefs.classic) {
                                  return _SozoClassicBar(
                                    index: _index,
                                    items: defs,
                                    shortsShowcaseKey:
                                        _shortsRefreshShowcaseKey,
                                    // _handleTabTap, not _onTabTap: it adds
                                    // reselect-to-refresh and no-ops on every other
                                    // tab. The coach-mark shown to classic users
                                    // described a gesture only the capsule had, so
                                    // following its instructions did nothing.
                                    // Double-tap stays as the additional shortcut.
                                    onTap: _handleTabTap,
                                    onShortsDoubleTap: _refreshShorts,
                                  );
                                }
                                // Glass / Solid: a floating capsule inset 16 each side.
                                final nativeIosBar =
                                    PlatformInfo.isIOS &&
                                    PlatformInfo.isIOS26OrHigher();
                                return Padding(
                                  padding: EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    // The native bar reserves the home-indicator
                                    // inset itself: the package sizes it from
                                    // `UITabBar.sizeThatFits`, and a UITabBar folds
                                    // the bottom safe area into that height. Adding
                                    // the inset again here counted it twice and
                                    // floated the bar a safe area's worth too high,
                                    // leaving a gap under it. The Flutter capsule
                                    // has no such notion and still needs it.
                                    nativeIosBar
                                        ? 12
                                        : MediaQuery.paddingOf(context).bottom +
                                              12,
                                  ),
                                  // A fixed 16dp inset is a capsule on a phone and a
                                  // full-width band on a foldable or a tablet, where
                                  // it stops reading as a floating control at all.
                                  // Nothing changes below 480dp.
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 480,
                                      ),
                                      // iOS 26+ gets the system's own tab bar;
                                      // everywhere else keeps the shader capsule.
                                      // `classic` is handled above and is an
                                      // explicit user choice on every platform.
                                      child: nativeIosBar
                                          ? _SozoNativeGlassBar(
                                              index: _index,
                                              items: defs,
                                              onTabSelected: _handleTabTap,
                                            )
                                          : _SozoGlassCapsule(
                                              index: _index,
                                              items: defs,
                                              glass: style == NavPrefs.glass,
                                              shortsShowcaseKey:
                                                  _shortsRefreshShowcaseKey,
                                              onTabSelected: _handleTabTap,
                                            ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

/// iOS-26 "Liquid Glass" FLOATING capsule — the MOBILE bottom nav.
///
/// Built on liquid_glass_widgets' [GlassTabBar.bottom]. Mounted only from the
/// mobile Scaffold branch as a bottom-center overlay with `extendBody: true`, so
/// the content scrolling behind it is refracted/blurred (native iOS-26 look).
/// Desktop keeps [_SozoFloatingNav]; this is never mounted on desktop, and the
/// glass shaders are pre-warmed / wrapped mobile-only in main.dart.
///
/// The packaged bar exposes no per-tab GlobalKey or double-tap, so: the Shorts
/// refresh Showcase highlights the whole capsule (Shorts is the central tab),
/// and double-tap-to-refresh becomes re-tapping the already-active Shorts tab
/// (see [_MainPageState._handleTabTap]).
/// The capsule bar on its own, solid so a test needs no shaders.
@visibleForTesting
Widget glassCapsuleForTest({
  required int index,
  required List<AppTabDef> items,
  required ValueChanged<int> onTabSelected,
}) => _SozoGlassCapsule(
  index: index,
  items: items,
  glass: false,
  shortsShowcaseKey: GlobalKey(),
  onTabSelected: onTabSelected,
);

class _SozoGlassCapsule extends StatelessWidget {
  const _SozoGlassCapsule({
    required this.index,
    required this.items,
    required this.glass,
    required this.shortsShowcaseKey,
    required this.onTabSelected,
  });

  final int index;
  final List<AppTabDef> items;

  /// When false, render a shader-free solid dark capsule (lighter for weak
  /// devices / users who turned liquid glass off in Profile → Appearance).
  final bool glass;

  final GlobalKey shortsShowcaseKey;
  final ValueChanged<int> onTabSelected;

  static const double _barHeight = 62;

  // Refractive dark glass — matches the app's dark surfaces (dark backer pad).
  // The rim is deliberately quiet: a bright specular edge on a dark capsule
  // reads as a drawn outline rather than as glass, so the highlight, the
  // fresnel glow and the refraction band are all kept thin.
  // Not const: `backerColor` is the page background, and that is a runtime
  // value now — on AMOLED the pad has to go to true black with the rest of the
  // app instead of staying a #1A1A1A slab floating on nothing.
  /// Values are PRE-NORMALISED for [GlassQuality.standard].
  ///
  /// The package normalises these itself on the premium path, but sets
  /// `skipNormalization = true` at standard and passes them through raw. The
  /// same numbers therefore read very differently between tiers, so the
  /// normalisation factors are applied here by hand — thickness x0.4,
  /// lightIntensity x0.6, ambientStrength x0.4. Without this the capsule looks
  /// heavy-handed: a fat outline and a hot top edge instead of a quiet rim.
  static LiquidGlassSettings get _glassSettings => LiquidGlassSettings(
    thickness: 1.6, // barely a rim — the edge should be felt, not drawn
    blur: 14, // real frosting: what makes it read as glass and not a tint
    chromaticAberration: 0.08, // barely-there edge tint
    refractiveIndex: 1.5,
    saturation: 1.08,
    lightIntensity: 0.1, // a sheen where light catches, not a stroke
    ambientStrength: 0.4, // 1.0 pre-normalised
    // `glowIntensity` deliberately absent: the bar's glass never reads it. It
    // is an indicator-shader parameter, reachable only through an
    // `indicatorSettings:` argument this call site does not pass, so setting it
    // here was tuning nothing.
    glassColor: const Color(0x0AFFFFFF), // faint white sheen
    // 42%, not 90%.
    //
    // The old 90% was written when the pad was never actually drawn — the
    // package silently discards `backerColor` on the premium path the bar used
    // to run. Once the tier moved to `standard` the value started applying, and
    // a 90%-opaque pad is not glass: nothing shows through it, so the capsule
    // read as a dark slab with a ring around it.
    //
    // Glass has to let the page move behind it. That is the whole effect.
    backerColor: AppColors.background.withValues(alpha: 0.42),
    whitenStrength: 0.0,
  );

  // Solid (glass off): a near-opaque dark pad, no blur/refraction — the cheap,
  // always-smooth path.
  static LiquidGlassSettings get _solidSettings => LiquidGlassSettings(
    thickness: 0,
    blur: 0,
    chromaticAberration: 0,
    refractiveIndex: 1,
    saturation: 1,
    lightIntensity: 0,
    ambientStrength: 0,
    glassColor: const Color(0x00000000),
    // On AMOLED the page IS #000000, so a 94%-black pad on a black page has no
    // body contrast at all and the capsule dissolves into the screen. The faint
    // halo behind it cannot carry the shape on its own — it is a couple of
    // percent of luminance. Lifting the pad off pure black is what gives the
    // capsule an edge there; every other theme keeps today's value.
    backerColor: AppColors.isBlack
        ? const Color(0xF00E0E0E)
        : AppColors.background.withValues(alpha: 0.941), // ~94% solid
    whitenStrength: 0.0,
  );

  @override
  Widget build(BuildContext context) {
    final density = NavigationDensity.of(context);
    final barHeight = _barHeight - 8 * density;
    // In Arabic the package's tab Row follows the ambient direction and lays
    // the tabs out right to left, but its tap, drag and indicator maths always
    // count from the left edge. So each tap landed on the mirror-image tab:
    // Home opened Profile, Search opened Downloads. The bar is therefore built
    // left to right in every locale, and in RTL it is handed the tabs reversed
    // with the index and the callback mirrored, which puts Home on the right
    // where Arabic readers expect it. liquid_glass_widgets fixed this the same
    // way upstream after 0.18.
    final rtl = Directionality.of(context) == ui.TextDirection.rtl;
    final last = items.length - 1;
    final bar = Directionality(
      textDirection: ui.TextDirection.ltr,
      child: GlassTabBar.bottom(
        tabs: [
          for (final it in rtl ? items.reversed : items)
            GlassTab(
              label: it.labelKey.tr(),
              icon: Icon(it.icon, size: 24 - 2 * density),
              activeIcon: Icon(it.activeIcon, size: 24 - 2 * density),
            ),
        ],
        selectedIndex: rtl ? last - index : index,
        onTabSelected: rtl ? (i) => onTabSelected(last - i) : onTabSelected,
        // Outer Positioned(left:16,right:16) owns the float inset; the bar expands
        // to fill it (tabWidth null) and its own padding is zeroed.
        tabWidth: null,
        horizontalPadding: 0,
        verticalPadding: 0,
        barHeight: barHeight,
        iconSize: 24 - 2 * density,
        barBorderRadius: barHeight / 2, // full capsule
        iconLabelSpacing: 4 - density,
        magnification: glass
            ? 1.12 - .10 * density
            : 1.0, // subtle iOS-26 lens on the selected tab
        indicatorPinchStrength: glass ? .3 * (1 - density) : 0.0,
        // The selected pill used to expand 4dp past the top and bottom of the
        // 62dp capsule on every tap, clipping against the rim.
        indicatorExpansion: EdgeInsets.symmetric(
          horizontal: 12 - 6 * density,
          vertical: 2 * (1 - density),
        ),
        // Selected-tab pill: a soft, restrained light pill on the dark body —
        // unless Appearance → "Colour the tab bar" is on, in which case the whole
        // selected state moves onto the accent. Off by default: the white pill is
        // a deliberate part of the shipped design, so it changes only when asked.
        indicatorColor: AppColors.isNavTinted
            ? AppColors.primary.withValues(alpha: glass ? 0.26 : 0.20)
            : Color(glass ? 0x22FFFFFF : 0x18FFFFFF),
        // `standard`, not `null`. Passing null does NOT mean "let the adaptive
        // scope decide" — the package resolves it against a `premium` fallback,
        // and the adaptive scope also *starts* at premium and only re-decides
        // after 270 rastered frames. So every cold start ran the heaviest shader
        // path, on every device, through the first tab switch and the first
        // Shorts video — and premium is the tier the package's own source flags
        // as the Mali/Impeller crash path.
        //
        // Standard fixes a second thing for free: `backerColor` (the near-opaque
        // capsule pad below) is silently dropped on the premium grouped path and
        // honoured on the lightweight one, so the capsule only now renders the
        // design that was already written here. It is also the shader
        // `LiquidGlassWidgets.initialize()` actually pre-warms.
        quality: glass ? GlassQuality.standard : GlassQuality.minimal,
        settings: glass ? _glassSettings : _solidSettings,
        // primaryLight, not primary: a selected icon is a small glyph on a dark
        // bar, and the lighter variant is the one that reads at that size.
        selectedIconColor: AppColors.isNavTinted
            ? AppColors.primaryLight
            : Colors.white,
        // #7A7A7A on the capsule body measured 4.14:1 — under the 4.5:1 WCAG AA
        // floor that a 10.5px label has to clear. #949494 is 5.7:1.
        unselectedIconColor: const Color(0xFF949494),
        selectedLabelColor: AppColors.isNavTinted
            ? AppColors.primaryLight
            : Colors.white,
        unselectedLabelColor: const Color(0xFF949494),
        // Clamped, not raw. The packaged bar shrinks the WHOLE tab — icon
        // included — to fit its label, and each tab scales independently, so at a
        // large system text scale the icons ended up different sizes across the
        // bar. Capping the scale at 1.2 keeps the row even; the label stays
        // readable because it is a one-word tab name, not body copy.
        labelFontSize: MediaQuery.textScalerOf(context).scale(12),
      ),
    );

    // The package drop shadow is light-mode only, so paint our own soft capsule
    // shadow behind the glass for the "floating" look on the dark UI.
    //
    // A black shadow only separates the bar from a background that is lighter
    // than black. Under AMOLED both are #000000 and the capsule dissolves into
    // the page, so there it swaps to a faint light halo — the only direction a
    // true-black page leaves to work in.
    final shadowed = Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(barHeight / 2),
                boxShadow: [
                  AppColors.isBlack
                      ? BoxShadow(
                          color: Colors.white.withValues(alpha: 0.10),
                          blurRadius: 18,
                          spreadRadius: -6,
                        )
                      : const BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 24,
                          spreadRadius: -4,
                          offset: Offset(0, 10),
                        ),
                ],
              ),
            ),
          ),
        ),
        bar,
      ],
    );

    // ── Taps and semantics are owned here, not by the package ──────────────
    //
    // The packaged bar is drawn, then made inert (`IgnorePointer` +
    // `ExcludeSemantics`) and a row of real hit targets is laid over it. That
    // single change fixes five separate defects, all of them in the package:
    //
    //  * **Taps landed on the wrong tab.** A discrete tap was routed through
    //    the horizontal-*drag* remap, which places the slot boundaries at
    //    26/42/58/74% of the bar instead of 20/40/60/80%. The outer ~27% of the
    //    2nd and 4th tabs opened their neighbour's page.
    //  * **Screen readers could not select a tab at all.** Every packaged tab
    //    is built with `onTap: null`, so its semantics node advertises
    //    button+selected but carries no tap action. TalkBack fell through to
    //    the bar-level node, whose synthesized tap lands at the render object's
    //    centre — always the middle tab, whichever one the user asked for.
    //  * **Duplicate and false semantics.** The masking path mounts both tab
    //    layers at once and marks a *range* selected, so a 5-tab bar emitted
    //    6-9 nodes with up to three of them announced as "selected".
    //  * **Selection committed on press, not release.** It fired from
    //    `onTapDown`; sliding a finger off never cancelled it, and one
    //    press-then-drag fired the callback twice with two different index
    //    formulas — on Shorts that double-refreshed the reel.
    //  * **The coach-mark spotlit the whole capsule** while its copy talks
    //    about one tab. It now sits on the Shorts slot, like the classic bar's.
    //
    // The price is the package's own press glow and drag-to-switch gesture.
    // Drag-to-switch is undiscoverable and currently fires selection twice, so
    // that is a trade worth making. The selected-tab lens still animates: it is
    // driven by `selectedIndex`, not by touch.
    return LayoutBuilder(
      builder: (context, constraints) {
        // Compact width follows the number of destinations, not a tiny
        // percentage of the screen. 56dp slots retain labels and touch space.
        final compactWidth = (items.length * 56.0).clamp(
          0.0,
          constraints.maxWidth,
        );
        final availableInset = (constraints.maxWidth - compactWidth) / 2;
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: availableInset * density),
          child: Stack(
            children: [
              // Pointers stay with the package; only its semantics are suppressed.
              //
              // Owning the taps here fixed the hit-region arithmetic, but it cost the
              // thing that makes the bar feel like the bar: while you drag, the
              // package moves its indicator *continuously* with your finger. That
              // motion cannot be reproduced from outside — `selectedIndex` is an int,
              // so an app-owned gesture can only snap between whole tabs, and a slow
              // swipe then gives no sign that anything is happening at all.
              //
              // So the gesture goes back. `ExcludeSemantics` stays: the accessibility
              // defects are in the package's *semantics* tree, not its gestures, and
              // the layer above supplies one correct, activatable node per tab —
              // which is what TalkBack was missing entirely.
              ExcludeSemantics(child: shadowed),
              Positioned.fill(
                child: _CapsuleTabLayer(
                  items: items,
                  index: index,
                  onTabSelected: onTabSelected,
                  shortsShowcaseKey: shortsShowcaseKey,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The bottom nav on iOS 26+: a real `UITabBar`, drawn by UIKit.
///
/// ## Why the platform's own bar and not a glass surface under Flutter widgets
///
/// Two earlier attempts got this wrong in the same way. The first drew a native
/// glass background with a Flutter pill on top — a flat rectangle over real
/// glass, which reads as a sticker. The second made the indicator glass too and
/// morphed it by hand. Both were rebuilding, badly, something the system
/// already ships: on iOS 26 a plain `UITabBar` *is* Liquid Glass, with the
/// selection indicator, its liquid morph, the scrub gesture, the haptics, the
/// minimise-on-scroll behaviour and VoiceOver all included and all correct.
///
/// So the app stops drawing an iOS tab bar and asks for one.
/// [IOS26NativeTabBar] from `adaptive_platform_ui` is that request: a
/// `UiKitView` over a real `UITabBar`, which is the approach the package's
/// author documents and the reason it exists.
///
/// ## Icons
///
/// UIKit wants SF Symbols, not Material glyphs, so [_sfSymbol] maps the app's
/// tabs by [TabId] — the ids are stable, the [IconData] are not. A tab with no
/// mapping falls back to a neutral symbol rather than crashing the bar.
class _SozoNativeGlassBar extends StatelessWidget {
  const _SozoNativeGlassBar({
    required this.index,
    required this.items,
    required this.onTabSelected,
  });

  final int index;
  final List<AppTabDef> items;
  final ValueChanged<int> onTabSelected;

  /// SF Symbol names for the app's tabs.
  ///
  /// Keyed on [TabId] rather than on the Material icon: the ids are the stable
  /// contract, and a redesign that swaps an icon must not silently blank the
  /// iOS bar.
  static ({String icon, String selected}) _sfSymbol(TabId id) => switch (id) {
    TabId.home => (icon: 'house', selected: 'house.fill'),
    TabId.search => (icon: 'magnifyingglass', selected: 'magnifyingglass'),
    TabId.shorts => (icon: 'play.rectangle', selected: 'play.rectangle.fill'),
    TabId.myList => (icon: 'bookmark', selected: 'bookmark.fill'),
    TabId.profile => (icon: 'person', selected: 'person.fill'),
    TabId.downloads => (
      icon: 'arrow.down.circle',
      selected: 'arrow.down.circle.fill',
    ),
    TabId.history => (icon: 'clock', selected: 'clock.fill'),
    TabId.following => (icon: 'heart', selected: 'heart.fill'),
    TabId.buff => (icon: 'sparkles', selected: 'sparkles'),
    TabId.liveTv => (icon: 'tv', selected: 'tv.fill'),
  };

  @override
  Widget build(BuildContext context) {
    // Hidden while another route is ARRIVING or fully arrived over the shell —
    // never while one is leaving.
    //
    // Liquid Glass samples what sits behind it in the *native* view hierarchy.
    // During a route transition the Flutter content behind this bar is being
    // re-composited into different layers, so for a few frames the material
    // has nothing readable to sample. `hidden` is the package's own answer to
    // this: its doc puts it in terms of modal sheets, but the cause is the same
    // platform-view compositing. It drives `container.isHidden` natively and
    // does not touch the Flutter layout, so nothing moves.
    //
    // The half that matters is WHEN THE UNHIDE IS ASKED FOR. `!isDismissed`
    // asked for it on the pop's *last* frame, and `setHidden` is an async
    // platform-channel round-trip: the bar stayed off screen for however long
    // that took to land, on a platform thread that has just been handed a
    // screenful of posters to decode. Coming back to Home that gap was long
    // enough to read as "the tab bar is gone", and taps in that window hit
    // nothing. Keying on the status asks for it the moment the pop STARTS
    // instead, which hands the channel the whole ~350ms of the transition —
    // and the outgoing page is still covering the bar for nearly all of it.
    final covering =
        ModalRoute.of(context)?.secondaryAnimation ?? kAlwaysDismissedAnimation;

    return MediaQuery(
      // The packaged bar takes its UIKit interface style from
      // `MediaQuery.platformBrightness` and pushes it to the native container
      // as `overrideUserInterfaceStyle`. That is the *phone's* Light/Dark
      // switch, not the app's — and Sozo has exactly one theme, pinned to
      // ThemeMode.dark. On a phone set to Light the system therefore drew a
      // light Liquid Glass bar: a white capsule with black labels, floating
      // under a black app. On iOS 26 the package configures no appearance at
      // all (`isTranslucent` + direct properties only), so the interface style
      // is the only lever there is — `unselectedItemTint` and friends are
      // dropped on that path.
      //
      // ios/Runner/Info.plist pins `UIUserInterfaceStyle` to Dark for the same
      // reason and covers every other native surface (keyboard, share sheet,
      // alerts). This states it again at the one call site whose *rendering*
      // depends on it, so the bar cannot silently go white again if the app
      // ever stops forcing the trait collection.
      data: MediaQuery.of(
        context,
      ).copyWith(platformBrightness: Brightness.dark),
      child: AnimatedBuilder(
        animation: covering,
        builder: (context, _) => IOS26NativeTabBar(
          hidden:
              covering.status == AnimationStatus.forward ||
              covering.status == AnimationStatus.completed,
          destinations: [
            for (final item in items)
              AdaptiveNavigationDestination(
                icon: _sfSymbol(item.id).icon,
                selectedIcon: _sfSymbol(item.id).selected,
                label: item.labelKey.tr(),
              ),
          ],
          selectedIndex: index,
          onTap: onTabSelected,
          // The accent applies to the selected item only; the material itself is
          // left alone. Tinting the glass recolours it rather than washing over
          // it, which is how an earlier version turned the whole bar into a flat
          // slab.
          tint: AppColors.isNavTinted ? AppColors.primary : null,
        ),
      ),
    );
  }
}

/// Per-tab semantics for a capsule bar, laid over the drawn material.
///
/// ## Why the app supplies these instead of the package
///
/// Every tab in the packaged bar is built with `onTap: null`, so its semantics
/// node advertises button+selected while carrying no tap action. TalkBack fell
/// through to the bar-level node, whose synthesized tap lands at the render
/// object's centre — so it always selected the middle tab, whichever one the
/// user asked for. The masking path also mounts both tab layers at once and
/// marks a *range* selected, which produced 6-9 nodes for a 5-tab bar with up
/// to three wrongly announced as selected.
///
/// So the packaged bar goes inside `ExcludeSemantics` and this supplies one
/// correct, activatable node per tab.
///
/// Pointers are deliberately *not* taken. Owning them would fix the package's
/// hit-region arithmetic too, but it costs the drag: while you slide a finger
/// along the bar the package moves its indicator continuously, and that cannot
/// be driven from outside — the only input the widget takes is `selectedIndex`,
/// an int, so an app-owned gesture can do nothing but snap between whole tabs.
/// A slow swipe then looks like nothing is happening. This layer therefore
/// takes no pointers at all: `Semantics` over an empty `SizedBox` is not a hit
/// target, so touches pass straight through to the bar beneath.
class _CapsuleTabLayer extends StatelessWidget {
  const _CapsuleTabLayer({
    required this.items,
    required this.index,
    required this.onTabSelected,
    required this.shortsShowcaseKey,
  });

  final List<AppTabDef> items;
  final int index;
  final ValueChanged<int> onTabSelected;
  final GlobalKey shortsShowcaseKey;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < items.length; i++)
          Expanded(
            child: _CapsuleTabSlot(
              label: items[i].labelKey.tr(),
              selected: i == index,
              onTap: () => onTabSelected(i),
              showcaseKey: items[i].id == TabId.shorts
                  ? shortsShowcaseKey
                  : null,
            ),
          ),
      ],
    );
  }
}

/// One tab's semantics node, and the Shorts coach-mark anchor.
///
/// Paints nothing and handles no pointers: the bar underneath is the visual and
/// [_CapsuleTabLayer]'s gesture layer is the input. This exists so a screen
/// reader has a per-tab node it can actually activate, positioned over the tab
/// it names.
class _CapsuleTabSlot extends StatelessWidget {
  const _CapsuleTabSlot({
    required this.label,
    required this.selected,
    required this.onTap,
    this.showcaseKey,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Set on the Shorts tab only, to anchor the refresh coach-mark.
  final GlobalKey? showcaseKey;

  @override
  Widget build(BuildContext context) {
    final slot = Semantics(
      button: true,
      selected: selected,
      label: label,
      onTap: onTap,
      child: const SizedBox.expand(),
    );

    final key = showcaseKey;
    if (key == null) return slot;

    return Showcase.withWidget(
      key: key,
      scope: _showcaseScope,
      tooltipPosition: TooltipPosition.top,
      targetBorderRadius: BorderRadius.circular(18),
      targetPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      targetTooltipGap: 18,
      overlayColor: Colors.black,
      overlayOpacity: 0.76,
      blurValue: 1.5,
      container: const _ShortsRefreshShowcaseCard(),
      child: slot,
    );
  }
}

/// Classic full-width frosted bottom bar — the ORIGINAL mobile nav, offered as a
/// style option (Profile → Appearance). Unlike the glass capsule it keeps the
/// per-tab Showcase anchor and double-tap-to-refresh, since each tab is its own
/// [_ClassicNavButton].
class _SozoClassicBar extends StatelessWidget {
  const _SozoClassicBar({
    required this.index,
    required this.items,
    required this.shortsShowcaseKey,
    required this.onTap,
    required this.onShortsDoubleTap,
  });

  final int index;
  final List<AppTabDef> items;
  final GlobalKey shortsShowcaseKey;
  final ValueChanged<int> onTap;
  final VoidCallback onShortsDoubleTap;

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.paddingOf(context).bottom;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
      child: ReducibleBlur(
        sigma: 22,
        reducedFill: AppColors.surface.withValues(alpha: 0.6),
        child: Container(
          height: 68 + bottomPad,
          decoration: BoxDecoration(
            // A translucent frosted surface (not near-black) so content shows
            // through the blur and the bar reads as frosted glass. Follows the
            // palette, so AMOLED gets a genuinely black frosted bar.
            color: AppColors.surface.withValues(alpha: 0.72),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: 0.10),
                width: 0.5,
              ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.only(
              top: 8,
              bottom: bottomPad == 0 ? 8 : bottomPad,
            ),
            child: Row(
              children: List.generate(
                items.length,
                (i) => Expanded(
                  child: _ClassicNavButton(
                    item: items[i],
                    selected: index == i,
                    showcaseKey: items[i].id == TabId.shorts
                        ? shortsShowcaseKey
                        : null,
                    onTap: () => onTap(i),
                    onDoubleTap: items[i].id == TabId.shorts
                        ? onShortsDoubleTap
                        : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClassicNavButton extends StatefulWidget {
  const _ClassicNavButton({
    required this.item,
    required this.selected,
    required this.showcaseKey,
    required this.onTap,
    required this.onDoubleTap,
  });

  final AppTabDef item;
  final bool selected;
  final GlobalKey? showcaseKey;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;

  @override
  State<_ClassicNavButton> createState() => _ClassicNavButtonState();
}

class _ClassicNavButtonState extends State<_ClassicNavButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final selectedColor = AppColors.isNavTinted
        ? AppColors.primaryLight
        : Colors.white;
    // Same AA floor as the capsule's labels — see the note there.
    final color = widget.selected ? selectedColor : const Color(0xFF949494);

    final button = Semantics(
      button: true,
      selected: widget.selected,
      label: widget.item.labelKey.tr(),
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapCancel: () => _setPressed(false),
        onTapUp: (_) => _setPressed(false),
        onTap: widget.onTap,
        onDoubleTap: widget.selected ? widget.onDoubleTap : null,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          scale: _pressed ? 0.92 : 1,
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: _pressed ? 0.68 : 1,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutBack,
                  scale: widget.selected ? 1.1 : 1,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      widget.selected
                          ? widget.item.activeIcon
                          : widget.item.icon,
                      key: ValueKey(
                        '${widget.item.labelKey}-${widget.selected}',
                      ),
                      size: 24,
                      color: color,
                      shadows: widget.selected
                          ? [
                              Shadow(
                                color: selectedColor.withValues(alpha: 0.28),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 160),
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: widget.selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    height: 1,
                  ),
                  child: Text(
                    widget.item.labelKey.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final key = widget.showcaseKey;
    if (key == null) return button;

    return Showcase.withWidget(
      key: key,
      scope: _showcaseScope,
      tooltipPosition: TooltipPosition.top,
      targetBorderRadius: BorderRadius.circular(18),
      targetPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      targetTooltipGap: 14,
      overlayColor: Colors.black,
      overlayOpacity: 0.76,
      blurValue: 1.5,
      container: const _ShortsRefreshShowcaseCard(),
      child: button,
    );
  }
}

/// Sozo-Desktop style floating bottom-center rounded pill navigation.
/// Desktop only — mobile uses [_SozoGlassCapsule]. Reuses the same 5 tabs.
class _SozoFloatingNav extends StatelessWidget {
  const _SozoFloatingNav({
    required this.index,
    required this.onTap,
    required this.items,
  });

  final int index;
  final ValueChanged<int> onTap;
  final List<AppTabDef> items;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(9999));

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          // `outer` keeps the lift without darkening the content that now
          // shows through the translucent fill.
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 28,
            offset: const Offset(0, 10),
            blurStyle: BlurStyle.outer,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ReducibleBlur(
          sigma: 22,
          reducedFill: AppColors.surface.withValues(alpha: 0.6),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppColors.surface.withValues(alpha: 0.72),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.10),
                width: 0.5,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < items.length; i++)
                  _NavCircle(
                    item: items[i],
                    selected: index == i,
                    onTap: () => onTap(i),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavCircle extends StatefulWidget {
  const _NavCircle({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final AppTabDef item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_NavCircle> createState() => _NavCircleState();
}

class _NavCircleState extends State<_NavCircle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    final color = active
        ? AppColors.primary
        : (_hover ? AppColors.textPrimary : AppColors.textSecondary);

    return Tooltip(
      message: widget.item.labelKey.tr(),
      preferBelow: false,
      verticalOffset: 34,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedScale(
            scale: _hover ? 1.2 : 1.0,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: Container(
              width: 50,
              height: 50,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? AppColors.primary.withValues(alpha: 0.14)
                    : Colors.transparent,
              ),
              child: Icon(
                active ? widget.item.activeIcon : widget.item.icon,
                color: color,
                size: 22,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The vertical navigation rail: Android TV's only shell, and the desktop shell
/// once the window is wide enough to carry one.
///
/// The bottom pill (mobile glass capsule, desktop floating pill) is a touch
/// idiom. It reads correctly on a phone and on a small window; across a 1400px
/// one it is a capsule stranded in the middle of an empty strip, with every tab
/// as far from the content as it is possible to put it. A rail on the leading
/// edge is what a window that wide has always wanted, and the 10-foot shell had
/// already built one.
///
/// It lives in a Stack ABOVE the content and animates 92 → 232 wide, so showing
/// the labels never reflows the page underneath — on a television because
/// reflowing under a moving D-pad cursor is disorienting, on a desktop because
/// the rail widens on hover and a page that jumps sideways whenever the pointer
/// drifts past it would be unusable.
///
/// The two arms differ only in what widens the rail and what reaching a button
/// means. A television drives it with a D-pad: the rail owns a [FocusScope],
/// widens while it holds focus, switches the tab as focus moves over it
/// (focus-follows-selection), and hands focus to the page body on OK, which
/// BACK then takes back — see [_MainPageState._buildTvShell] and the PopScope
/// above it. A desktop drives it with a pointer: it widens on hover and
/// switches the tab on click. Everything D-pad hangs off [scope], which is null
/// on desktop, so none of it can fire there.
class _SozoNavRail extends StatefulWidget {
  const _SozoNavRail({
    required this.index,
    required this.items,
    required this.onSelect,
    this.scope,
    this.onEnterContent,
  });

  final int index;
  final List<AppTabDef> items;

  /// TV: fired as D-pad focus lands on a button. Desktop: fired on click.
  final ValueChanged<int> onSelect;

  /// TV only — the scope the rail's buttons live in, so BACK can put focus back
  /// on the item the remote last sat on. Null on desktop, which has no focus
  /// model of its own to keep.
  final FocusScopeNode? scope;

  /// TV only: what OK does once a tab is already selected.
  final VoidCallback? onEnterContent;

  static const double collapsedWidth = 92;
  static const double expandedWidth = 232;

  @override
  State<_SozoNavRail> createState() => _SozoNavRailState();
}

class _SozoNavRailState extends State<_SozoNavRail> {
  bool _expanded = false;

  void _setExpanded(bool value) {
    if (_expanded == value) return;
    setState(() => _expanded = value);
  }

  @override
  Widget build(BuildContext context) {
    final scope = widget.scope;
    final rail = AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: _expanded
          ? _SozoNavRail.expandedWidth
          : _SozoNavRail.collapsedWidth,
      decoration: BoxDecoration(
        color: AppColors.navBackground,
        // Directional, to match the PositionedDirectional the desktop shell
        // places this rail with: the hairline belongs on the edge the content
        // is on, which is the right one in English and the left one in Arabic.
        border: BorderDirectional(
          end: BorderSide(color: AppColors.border, width: 0.6),
        ),
        boxShadow: _expanded
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 36,
                  offset: const Offset(10, 0),
                ),
              ]
            : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < widget.items.length; i++)
            _SozoRailButton(
              item: widget.items[i],
              selected: widget.index == i,
              expanded: _expanded,
              // Initial focus for the whole app lands on the active tab — on a
              // television, where there is nothing else to drive it. A desktop
              // rail must not claim the first focus of the window away from the
              // page the user is actually looking at.
              autofocus: scope != null && widget.index == i,
              onFocused: scope == null ? null : () => widget.onSelect(i),
              // OK on a television means "into the content": the tab is already
              // selected, because focus landing on the button selected it. A
              // click is the whole gesture on a desktop, so it has to select.
              onActivate: widget.onEnterContent ?? () => widget.onSelect(i),
            ),
        ],
      ),
    );
    if (scope == null) {
      return MouseRegion(
        onEnter: (_) => _setExpanded(true),
        onExit: (_) => _setExpanded(false),
        child: rail,
      );
    }
    return FocusScope(node: scope, onFocusChange: _setExpanded, child: rail);
  }
}

class _SozoRailButton extends StatefulWidget {
  const _SozoRailButton({
    required this.item,
    required this.selected,
    required this.expanded,
    required this.autofocus,
    required this.onFocused,
    required this.onActivate,
  });

  final AppTabDef item;
  final bool selected;
  final bool expanded;
  final bool autofocus;

  /// Null where focus does not select — i.e. everywhere but the television.
  final VoidCallback? onFocused;
  final VoidCallback onActivate;

  @override
  State<_SozoRailButton> createState() => _SozoRailButtonState();
}

class _SozoRailButtonState extends State<_SozoRailButton> {
  bool _focused = false;

  /// Only ever true on desktop: a television has no pointer to hover with, so
  /// this needs no platform test to stay out of the 10-foot shell's way.
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final highlighted = _focused || _hover;
    final active = widget.selected || highlighted;
    final color = active ? AppColors.textPrimary : AppColors.textSecondary;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: InkWell(
        // InkWell is already focusable and already answers ActivateIntent, so
        // the remote's OK button works through it once app.dart binds
        // select/gameButtonA to that intent.
        autofocus: widget.autofocus,
        onTap: widget.onActivate,
        onFocusChange: (v) {
          setState(() => _focused = v);
          if (v) widget.onFocused?.call();
        },
        onHover: (v) => setState(() => _hover = v),
        borderRadius: BorderRadius.circular(12),
        // The focus ring below is the affordance; suppress the default wash.
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            color: highlighted ? AppColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: highlighted ? AppColors.border : Colors.transparent,
              width: 0.6,
            ),
          ),
          child: Row(
            children: [
              // Brand accent as a 3px bar on the active tab — never a fill.
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOut,
                width: 3,
                height: widget.selected ? 20 : 0,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 11),
              Icon(
                widget.selected ? widget.item.activeIcon : widget.item.icon,
                size: 24,
                color: color,
              ),
              if (widget.expanded)
                // Expanded (not a fixed width) so the label can never overflow
                // mid-animation while the rail is still growing.
                Expanded(
                  child: AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: widget.expanded ? 1 : 0,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(start: 12),
                      child: Text(
                        widget.item.labelKey.tr(),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: color,
                          fontSize: 14,
                          fontWeight: widget.selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortsRefreshShowcaseCard extends StatelessWidget {
  const _ShortsRefreshShowcaseCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 276,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.navBackground.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 24,
            offset: const Offset(0, 12),
          ),
          BoxShadow(
            color: Colors.white.withValues(alpha: 0.06),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [AppColors.primary, AppColors.primaryDark],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.35),
                      blurRadius: 14,
                    ),
                  ],
                ),
                child: const Icon(
                  CupertinoIcons.arrow_2_circlepath,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'main.shorts_refresh_title'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    height: 1.1,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'main.shorts_refresh_body'.tr(),
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 13),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.09),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'main.tap_again'.tr(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => ShowcaseView.getNamed(_showcaseScope).dismiss(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'general.ok'.tr(),
                    style: const TextStyle(
                      color: Colors.black,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Large type gets real layout space, rather than scaling labels back down.
class ReadableNavigationBar extends StatelessWidget {
  const ReadableNavigationBar({
    super.key,
    required this.index,
    required this.items,
    required this.onTap,
  });
  final int index;
  final List<AppTabDef> items;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.navBackground,
    child: SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 480 ? 3 : 2;
          return Wrap(
            children: [
              for (var i = 0; i < items.length; i++)
                SizedBox(
                  width: constraints.maxWidth / columns,
                  child: Semantics(
                    selected: i == index,
                    button: true,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            Icon(
                              i == index ? items[i].activeIcon : items[i].icon,
                              color: i == index
                                  ? AppColors.primaryLight
                                  : AppColors.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                items[i].labelKey.tr(),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: i == index
                                      ? AppColors.textPrimary
                                      : AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
