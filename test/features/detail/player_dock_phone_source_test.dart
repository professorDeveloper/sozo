// What the phone's corner player depends on inside PlayerPage, which cannot be
// pumped here (see player_dock_source_test.dart). The moving parts themselves
// are in player_dock_phone_host_test.dart.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String page(String part) =>
      File('lib/features/detail/presentation/pages/$part').readAsStringSync();

  /// From [start] to the closing brace of that member.
  String member(String source, String start) {
    final at = source.indexOf(start);
    expect(at, isNonNegative, reason: start);
    final rest = source.substring(at);
    return rest.substring(0, rest.indexOf('\n  }\n'));
  }

  test('docking gives the screen back, after the route has gone', () {
    final dock = member(page('player_page.pip.dart'), '_dockToCorner() async');
    expect(
      dock.indexOf('_leaveScreen()'),
      greaterThan(dock.indexOf('context.pop()')),
    );
    expect(dock, contains('if (_phoneDocked) _leaveScreen();'));
    final leave = member(page('player_page.mini.dart'), 'void _leaveScreen()');
    expect(leave, contains('_restoreAppScreen()'));
    expect(leave, contains('_handBackBrightness()'));
  });

  test('expanding takes it again', () {
    final expand = member(
      page('player_page.pip.dart'),
      'void _expandFromDock()',
    );
    expect(expand, contains('if (PlayerDock.onPhone) _takeScreenBack();'));
    final take = member(page('player_page.mini.dart'), 'void _takeScreenBack');
    expect(take, contains('_enterFullscreen()'));
    expect(take, contains('_reapplyBrightness()'));
  });

  test('closing from the corner leaves the screen as the app has it', () {
    expect(
      member(page('player_page.pip.dart'), '_restoreSystemUi() async'),
      contains('if (!_docked) await _restoreAppScreen();'),
    );
  });

  test('in the background a docked phone player pauses', () {
    expect(
      page('player_page.dart'),
      contains('inPip: (_isPip && !_phoneDocked) || _pipTracker.active,'),
    );
    expect(
      member(page('player_page.system.dart'), 'void _syncAutoPip()'),
      contains('!_docked &&'),
    );
  });

  test('it does not play on behind the PIN pad', () {
    final resume = member(
      page('player_page.dart'),
      'void _resumeOnceUnlocked()',
    );
    expect(
      resume.indexOf('_lockGate.isLocked'),
      lessThan(resume.indexOf('c.play()')),
    );
    expect(resume, contains('isMobilePlatform &&'));
  });

  test('the button is on both top bars, and not on the desktop', () {
    final controls = page('player_page.controls.dart');
    expect(
      'if (_canMinimise) _minimiseButton()'.allMatches(controls).length,
      2,
    );
    expect(controls, contains("id: 'minimise',"));
    expect(
      page('player_page.mini.dart'),
      contains('bool get _canMinimise => !isDesktopPlatform && _canDock;'),
    );
  });

  test('playing silences a Short, and a Short silences it', () {
    final focus = RegExp(
      r'SoloSound\.take\([\s\S]{0,90}engineTakesFocus: c\.handlesAudioFocus',
    );
    final media = page('player_page.media.dart');
    expect(media, contains('_yieldSound,'));
    expect(media, contains(focus));
    final short = File(
      'lib/features/shorts/presentation/widgets/short_reel_item.dart',
    ).readAsStringSync();
    expect(short, contains(focus));
    // One way to start, so none of them forgets to say so.
    expect('.play();'.allMatches(short).length, 1);
    final quiz = File(
      'lib/features/trivia/presentation/pages/game_page.dart',
    ).readAsStringSync();
    expect('.play();'.allMatches(quiz).length, 1);
    expect(quiz, contains(focus));
  });

  test('the page under it keeps the keyboard', () {
    final source = page('player_page.dart');
    expect(source, contains('_docked && !_phoneDocked && !_keyFocus.hasFocus'));
    expect(source, contains('autofocus: !_docked,'));
  });
}
