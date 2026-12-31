import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/navigation/shortcuts_panel.dart';
import 'package:soplay/core/system/desktop_window.dart';

/// Whether the command key of this computer is Cmd rather than Ctrl.
bool get usesCommandKey => defaultTargetPlatform == TargetPlatform.macOS;

/// The computer's keyboard for the whole app: it hears what the focused
/// control, the page and the player left.
///
/// Silent over the player and the reader, which have their own keys, behind a
/// dialog, before Home and while the app is locked. While something is being
/// typed only the keys that type nothing are heard: the ones with Ctrl, Cmd or
/// Alt, and F5 and F11.
class DesktopShortcuts extends StatelessWidget {
  const DesktopShortcuts({
    super.key,
    required this.router,
    required this.nav,
    required this.popupOpen,
    required this.isLocked,
    required this.child,
  });

  final GoRouter router;
  final NavController nav;
  final ValueListenable<bool> popupOpen;
  final ValueGetter<bool> isLocked;
  final Widget child;

  static const Set<String> _ownKeys = {'/player', '/reader'};

  NavigatorState? get _navigator =>
      router.routerDelegate.navigatorKey.currentState;

  /// A dialog if one is open, otherwise the page. (GoRouter.pop() ignores
  /// dialogs and would pop the page under one.)
  bool _dismiss() {
    final navigator = _navigator;
    if (navigator == null || !navigator.canPop()) return false;
    navigator.maybePop();
    return true;
  }

  static bool _typing() =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorStateOfType<EditableTextState>() !=
      null;

  /// Whether [event] is this key: by its letter, or by its place on a keyboard
  /// that writes another alphabet, where Ctrl+K is Ctrl+Л.
  static bool _is(
    KeyEvent event,
    LogicalKeyboardKey letter,
    PhysicalKeyboardKey place,
  ) =>
      event.logicalKey == letter ||
      (event.logicalKey.keyId > 0x7f &&
          event.logicalKey.keyId <= 0x10ffff &&
          event.physicalKey == place);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (isLocked()) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent && !_dismiss()) {
        if (!DesktopWindow.fullscreen.value) return KeyEventResult.ignored;
        DesktopWindow.setFullscreen(false);
      }
      return KeyEventResult.handled;
    }

    final pages = router.routerDelegate.currentConfiguration.matches;
    if (pages.isEmpty ||
        pages.first.matchedLocation != '/main' ||
        _ownKeys.contains(pages.last.matchedLocation) ||
        popupOpen.value) {
      return KeyEventResult.ignored;
    }

    final held = HardwareKeyboard.instance;
    final command = usesCommandKey
        ? held.isMetaPressed && !held.isControlPressed && !held.isAltPressed
        : held.isControlPressed && !held.isMetaPressed && !held.isAltPressed;
    final plain =
        !held.isMetaPressed && !held.isControlPressed && !held.isAltPressed;
    // What a Mac calls full screen: there F11 belongs to the system.
    if (usesCommandKey &&
        held.isMetaPressed &&
        held.isControlPressed &&
        event is KeyDownEvent &&
        _is(event, LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF)) {
      DesktopWindow.toggleFullscreen();
      return KeyEventResult.handled;
    }
    final action = command
        ? _withCommand(event)
        : held.isAltPressed && !held.isControlPressed && !held.isMetaPressed
        ? (key == LogicalKeyboardKey.arrowLeft && !usesCommandKey
              ? _dismiss
              : null)
        : plain
        ? _alone(node, event)
        : null;
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  VoidCallback? _withCommand(KeyEvent event) {
    if (event is KeyRepeatEvent) return null;
    if (HardwareKeyboard.instance.isShiftPressed) return null;
    if (_is(event, LogicalKeyboardKey.keyK, PhysicalKeyboardKey.keyK) ||
        _is(event, LogicalKeyboardKey.keyF, PhysicalKeyboardKey.keyF)) {
      return _search;
    }
    if (_is(event, LogicalKeyboardKey.keyR, PhysicalKeyboardKey.keyR)) {
      return _refresh;
    }
    if (_is(event, LogicalKeyboardKey.comma, PhysicalKeyboardKey.comma)) {
      return () => _open('/settings');
    }
    if (usesCommandKey &&
        _is(
          event,
          LogicalKeyboardKey.bracketLeft,
          PhysicalKeyboardKey.bracketLeft,
        )) {
      return _dismiss;
    }
    // By place: a French keyboard writes its digits with Shift.
    final tab = _digits.indexOf(event.physicalKey) % 9;
    return _digits.contains(event.physicalKey) && tab < nav.tabCount
        ? () => _toTab(tab)
        : null;
  }

  static const List<PhysicalKeyboardKey> _digits = [
    PhysicalKeyboardKey.digit1,
    PhysicalKeyboardKey.digit2,
    PhysicalKeyboardKey.digit3,
    PhysicalKeyboardKey.digit4,
    PhysicalKeyboardKey.digit5,
    PhysicalKeyboardKey.digit6,
    PhysicalKeyboardKey.digit7,
    PhysicalKeyboardKey.digit8,
    PhysicalKeyboardKey.digit9,
    PhysicalKeyboardKey.numpad1,
    PhysicalKeyboardKey.numpad2,
    PhysicalKeyboardKey.numpad3,
    PhysicalKeyboardKey.numpad4,
    PhysicalKeyboardKey.numpad5,
    PhysicalKeyboardKey.numpad6,
    PhysicalKeyboardKey.numpad7,
    PhysicalKeyboardKey.numpad8,
    PhysicalKeyboardKey.numpad9,
  ];

  VoidCallback? _alone(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.f11) return DesktopWindow.toggleFullscreen;
      if (key == LogicalKeyboardKey.f5 ||
          key == LogicalKeyboardKey.browserRefresh) {
        return _refresh;
      }
      if (key == LogicalKeyboardKey.goBack ||
          key == LogicalKeyboardKey.browserBack) {
        return _dismiss;
      }
    }
    if (_typing()) return null;
    if (event is KeyDownEvent) {
      if (event.character == '?' || key == LogicalKeyboardKey.question) {
        return _help;
      }
      if (event.character == '/' || key == LogicalKeyboardKey.slash) {
        return HardwareKeyboard.instance.isShiftPressed ? _help : _search;
      }
    }
    return _scrolling(node, key);
  }

  /// The keys every browser scrolls a page with. The arrows only while no
  /// control has the focus: with one they move from control to control.
  VoidCallback? _scrolling(FocusNode node, LogicalKeyboardKey key) {
    final focused = FocusManager.instance.primaryFocus;
    final loose =
        focused == null || focused == node || focused is FocusScopeNode;
    final arrow =
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp;
    if (arrow && !loose) return null;
    if (!arrow &&
        key != LogicalKeyboardKey.pageDown &&
        key != LogicalKeyboardKey.pageUp &&
        key != LogicalKeyboardKey.home &&
        key != LogicalKeyboardKey.end) {
      return null;
    }
    return () {
      final page = _pageScroll();
      if (page == null) return;
      final view = page.viewportDimension;
      final to = switch (key) {
        LogicalKeyboardKey.home => page.minScrollExtent,
        LogicalKeyboardKey.end => page.maxScrollExtent,
        LogicalKeyboardKey.pageDown => page.pixels + view * 0.85,
        LogicalKeyboardKey.pageUp => page.pixels - view * 0.85,
        LogicalKeyboardKey.arrowDown => page.pixels + 90,
        _ => page.pixels - 90,
      }.clamp(page.minScrollExtent, page.maxScrollExtent);
      if (MediaQuery.disableAnimationsOf(_navigator!.context) ||
          (to - page.pixels).abs() > view * 2) {
        page.jumpTo(to);
      } else {
        page.animateTo(
          to,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
        );
      }
    };
  }

  void _toTab(int index) {
    if (router.routerDelegate.currentConfiguration.matches.length > 1) {
      router.go('/main');
    }
    nav.goTo(index);
    if (nav.isActive(TabId.search)) nav.searchCaret.value = true;
  }

  void _search() {
    if (router.routerDelegate.currentConfiguration.matches.length > 1) {
      router.go('/main');
    }
    nav.searchCaret.value = true;
    nav.goToId(TabId.search);
  }

  void _open(String path) {
    final pages = router.routerDelegate.currentConfiguration.matches;
    if (pages.last.matchedLocation != path) router.push(path);
  }

  void _help() => showShortcutsPanel(_navigator!.context);

  void _refresh() {
    RefreshIndicatorState? found;
    _visit((state) {
      if (state is RefreshIndicatorState) found ??= state;
    });
    found?.show();
  }

  /// The biggest list on the page in front: what the wheel would move in its
  /// middle.
  ScrollPosition? _pageScroll() {
    ScrollPosition? found;
    var area = 0.0;
    _visit((state) {
      if (state is! ScrollableState ||
          axisDirectionToAxis(state.axisDirection) != Axis.vertical) {
        return;
      }
      final box = state.context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) return;
      final position = state.position;
      if (!position.hasContentDimensions ||
          position.maxScrollExtent <= position.minScrollExtent) {
        return;
      }
      final here = box.size.width * box.size.height;
      if (here > area) {
        area = here;
        found = position;
      }
    });
    return found;
  }

  /// Every state on the page in front. A covered page and a hidden tab have
  /// their tickers off.
  void _visit(ValueChanged<State> visitor) {
    void visit(Element element) {
      final widget = element.widget;
      if (widget is TickerMode && !widget.enabled) return;
      if (widget is Offstage && widget.offstage) return;
      if (element is StatefulElement) visitor(element.state);
      element.visitChildren(visit);
    }

    (_navigator?.context as Element?)?.visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    // The mouse's back button does what Escape does.
    onPointerDown: (event) {
      if (event.kind == PointerDeviceKind.mouse &&
          event.buttons & kBackMouseButton != 0 &&
          !isLocked()) {
        _dismiss();
      }
    },
    child: Focus(autofocus: true, onKeyEvent: _onKey, child: child),
  );
}
