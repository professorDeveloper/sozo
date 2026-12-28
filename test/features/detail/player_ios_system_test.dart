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
