import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/playback/player_system_policy.dart';

/// The Swift side runs on no test machine, so what the two sides say to each
/// other is read from the sources: a name only one of them knows is a button
/// that does nothing.
void main() {
  String read(String path) => File(path).readAsStringSync();
  Set<String> all(String source, String pattern) => {
    for (final m in RegExp(pattern, dotAll: true).allMatches(source))
      m.group(1)!,
  };

  const pages = 'lib/features/detail/presentation/pages';
  final system = read('ios/Runner/NativePlayerSystem.swift');
  final pip = read('ios/Runner/NativePip.swift');
  final page = read('$pages/player_page.system.dart');

  test('every call the page makes is one Swift answers', () {
    final asked = {
      ...all(page, r"_systemInvoke\(\s*'(\w+)'"),
      ...all(read('lib/core/player/phone_audio.dart'), r"_say\('(\w+)'\)"),
    };
    expect(asked, contains('releaseAudio'));
    expect(all(system, r'case "(\w+)":\n'), containsAll(asked));
  });

  test('every command Swift sends is one the page obeys', () {
    final sent = all(system, r'command\((?:on \? )?"(\w+)"');
    expect(sent, {
      'play',
      'pause',
      'forward',
      'rewind',
      'next',
      'prev',
      'seek',
    });
    final obeyed = page.substring(page.indexOf('void _onMediaCommand'));
    for (final action in sent) {
      expect(obeyed, contains("'$action'"));
    }
    // The floating window has one episode, so no next and no previous.
    for (final action in sent.difference({'next', 'prev'})) {
      expect(pip, contains('case "$action"'));
    }
  });

  test('what Swift says about the window and calls is listened for', () {
    final heard = page + read('$pages/player_page.pip.dart');
    for (final said in {
      ...all(system, r'say\("(\w+)"'),
      ...all(pip, r'invokeMethod\("(\w+)"'),
    }.difference({'started'})) {
      expect(heard, contains("case '$said'"));
    }
  });

  test('a call is named the way the page reads it', () {
    final events = all(system, r'"event": "(\w+)"');
    expect(events.map(audioFocusEventFromWire), {
      AudioFocusEvent.lossTransient,
      AudioFocusEvent.gain,
    });
  });

  test('the window hands back a position the page seeks to verbatim', () {
    // Nothing between the window's scrubber and the in-app playhead: the page
    // seeks to the millisecond it was given, so the Swift half is the only
    // place a few seconds can be lost. `jump` therefore seeks as exactly as
    // `start` does and reports only a seek that finished, or expanding out of
    // the window would land on the nearest keyframe instead.
    final body = read('$pages/player_page.pip.dart');
    final stopped = body.substring(
      body.indexOf("case 'stopped':"),
      body.indexOf('void _endIosPip'),
    );
    expect(stopped, contains('c.seekTo(at)'));
    expect(
      body,
      matches(
        RegExp(r"final at = Duration\(\s*milliseconds: \(args\['positionMs'\]"),
      ),
      reason: 'the milliseconds the window gave, unrounded and unnudged',
    );
    final jump = pip.substring(
      pip.indexOf('func jump('),
      pip.indexOf('switch action'),
    );
    expect(jump, contains('toleranceBefore: .zero'));
    expect(jump, contains('toleranceAfter: .zero'));
    expect(jump, contains('guard finished else { return }'));
  });

  test('the window opens a download, whose address is a bare path', () {
    final start = pip.substring(pip.indexOf('private func start('));
    expect(
      start.substring(0, start.indexOf('AVURLAsset(')),
      contains('raw.hasPrefix("/") ? URL(fileURLWithPath: raw)'),
    );
  });

  test('every Swift file is in the Xcode project', () {
    final project = read('ios/Runner.xcodeproj/project.pbxproj');
    for (final file in Directory('ios/Runner').listSync()) {
      final name = file.uri.pathSegments.last;
      if (!name.endsWith('.swift')) continue;
      expect(project, contains('/* $name in Sources */'), reason: name);
    }
  });

  test('a phone previews HLS, on either system', () {
    final controls = read('$pages/player_page.controls.dart');
    final gate = controls.substring(
      controls.indexOf('get _canGeneratePreview'),
    );
    expect(gate.substring(0, gate.indexOf(';')), isNot(contains('_isHls')));
    final app = read('ios/Runner/AppDelegate.swift');
    expect(app, contains('HlsFrames.shared.open'));
  });
}
