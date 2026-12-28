import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Gates on the three defects viewers actually wrote in about.
///
/// These read source rather than driving the widgets, for the same trade
/// `player_history_cadence_test` sets out: `_EpisodesPageState` needs a
/// provider, a Hive box and a route, `MangayomiBridge` needs a JavaScript
/// runtime with a real extension loaded, and `_PlayerPageState` needs a
/// platform video controller. Every defect below is a *missing* branch, which
/// is exactly the shape a widget test passes on for the wrong reason.
///
/// What was reported, and what each gate holds:
///
///   * "only one subtitle to select was shown in the select menu" — an
///     extension that lists the same video once per language had every entry
///     after the first dropped whole, subtitles and all.
///   * "I'll struggle to find an episode if there are many in a season" —
///     typing an episode number searched it as a substring, so 12 returned 112,
///     120-129 and 1200-1299 along with it.
///   * the 2x hold-to-boost stuck on: the notification shade over a held finger
///     ends the hold with a PointerCancel and no gesture callback, and
///     backgrounding ends it with nothing at all.
void main() {
  String read(String path) => File(path).readAsStringSync();

  /// Throws rather than `expect`s: a gate that silently matches nothing is
  /// worse than no gate, because it reads as green forever after the rename.
  String between(String source, String from, String to) {
    final start = source.indexOf(from);
    final end = source.indexOf(to, start + 1);
    if (start == -1 || end == -1) {
      throw StateError(
        'cannot gate the span `$from` .. `$to` — one end was renamed or '
        'removed, so this test is no longer testing anything. Update the gate '
        'with the refactor.',
      );
    }
    return source.substring(start, end);
  }

  group('an extension that repeats a video keeps its subtitles', () {
    final bridge = read('lib/features/extensions/data/mangayomi_bridge.dart');

    test('a duplicate url skips the video, not the whole entry', () {
      // The `continue` that used to sit on `!seen.add(url)` took the entry's
      // subtitle list with it. The duplicate now only guards the video push.
      expect(
        bridge,
        isNot(contains('if (url.isEmpty || !seen.add(url)) continue;')),
        reason: 'the duplicate-url guard skips the entry again, so an '
            'extension that lists one video per language is back to a '
            'single-track picker',
      );
      expect(bridge, contains('final duplicateVideo = !seen.add(url);'));
    });

    test('the subtitles are read after the video is skipped', () {
      final loop = between(
        bridge,
        'final duplicateVideo = !seen.add(url);',
        'final subs = e[',
      );
      // `subtitles` is read below the guarded push, so reaching it must not
      // depend on the video having been added.
      expect(
        loop.contains('if (!duplicateVideo) {'),
        isTrue,
        reason: 'the video push is no longer the thing the duplicate guards',
      );
      expect(
        loop,
        isNot(contains('if (duplicateVideo) continue;')),
        reason: 'a duplicate video must not stop the entry being read for '
            'subtitles — that is the reported defect',
      );
    });
  });

  group('an episode number is searched as a number', () {
    final page = read(
      'lib/features/detail/presentation/pages/episodes_page.dart',
    );

    test('a digits-only query matches the episode exactly', () {
      final filter = between(
        page,
        'final number = int.tryParse(_query);',
        'return [',
      );
      expect(filter, contains('if (number != null)'));
      expect(
        page,
        contains('_episodes[i].episode == number'),
        reason: 'a numeric query is back to a substring match, so 12 lists '
            '112 and 1200-1299 with it',
      );
    });

    test('a text query is still a substring search', () {
      // Only numbers became exact. Titles stay findable by fragment, which is
      // the whole point of the field for a named run.
      expect(page, contains('.toLowerCase().contains('));
    });
  });

  group('the hold-to-boost does not survive the hold', () {
    final player = read(
      'lib/features/detail/presentation/pages/player_page.dart',
    );
    final gestures = read(
      'lib/features/detail/presentation/pages/player_page.gestures.dart',
    );

    test('the release is its own method, not just the gesture end', () {
      // onLongPressCancel cannot carry this: Flutter stops calling it once the
      // recogniser has won the arena, which is before any of these paths.
      expect(gestures, contains('void _releaseSpeedBoost()'));
      expect(
        gestures,
        contains('_onLongPressEnd(LongPressEndDetails _) => _releaseSpeedBoost()'),
      );
    });

    test('a cancelled pointer releases it', () {
      final listener = between(player, 'onPointerCancel:', 'child: NativeControlsScope');
      expect(
        listener,
        contains('_releaseSpeedBoost()'),
        reason: 'the shade coming down over a held finger leaves playback at '
            '2x with the badge on screen',
      );
    });

    test('leaving the app releases it', () {
      final backgrounded = between(
        player,
        'case AppLifecycleState.paused:',
        'case AppLifecycleState.resumed:',
      );
      expect(
        backgrounded,
        contains('_releaseSpeedBoost()'),
        reason: 'coming back to the app must not come back at 2x',
      );
    });
  });

  group('an open panel owns the gestures on the picture', () {
    final gestures = read(
      'lib/features/detail/presentation/pages/player_page.gestures.dart',
    );

    test('every gesture path asks the one question', () {
      // Two reports, one cause: the player's gesture detector is an ancestor of
      // the whole Stack, so it keeps receiving touches under the quality and
      // episode panel. Pulling the sheet's grab handle slid the screen
      // brightness, and a tap beside the panel hid the controls behind it.
      expect(gestures, contains('bool get _panelOwnsGesture'));
      expect(
        '_panelOwnsGesture'.allMatches(gestures).length,
        greaterThanOrEqualTo(4),
        reason:
            'the tap, the drag and the pinch each have to consult the '
            'gate — a path that skips it acts on the video behind the panel',
      );
    });

    test('a tap closes the panel instead of toggling the controls', () {
      final tap = between(gestures, 'void _onVideoTap(', 'void _runTapAction(');
      expect(
        tap,
        contains('_closePanel()'),
        reason:
            'the tap a viewer means as "put the panel away" is back to '
            'toggling the controls underneath it',
      );
      // The gate returns before the tracker is consulted, so the panel must no
      // longer be a condition on seeking as well: that split is what let the
      // two paths disagree.
      expect(tap, isNot(contains('canSeek: ready && !_isLive && _panel')));
    });

    test('a pull downwards closes it and nothing else moves', () {
      final pan = between(
        gestures,
        'void _onPanUpdate(',
        'Future<void> _rebaseSwipeLevel(',
      );
      final gate = between(
        pan,
        'if (_panelOwnsGesture) {',
        'if (_dragIsHorizontal',
      );
      expect(
        gate,
        contains('_closePanel()'),
        reason:
            'the grab handle has no recogniser of its own, so this is the '
            'only thing that moves the sheet',
      );
      expect(gate, contains('_kPanelDismissDragPx'));
      expect(
        gate.indexOf('return;'),
        greaterThan(gate.indexOf('_closePanel()')),
        reason:
            'the gate has to return, or the drag falls through into the '
            'brightness and volume slides it was meant to replace',
      );
    });
  });
}
