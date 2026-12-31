import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/app_updater/presentation/release_notes.dart';

List<String> _read(String raw) => [
  for (final line in readReleaseNotes(raw)) '${line.kind.name}: ${line.text}',
];

void main() {
  test('a post: a tagline, then lines that lead with their subject', () {
    final lines = readReleaseNotes(
      'Folders for your list.\n'
      '\n'
      '- **Folders** Sort My List your way.\n'
      '- **Tonight:** One title at a time.\n',
    );
    expect(lines.map((line) => line.kind), [
      NoteKind.tagline,
      NoteKind.bullet,
      NoteKind.bullet,
    ]);
    expect(lines[1].spans, [
      (text: 'Folders', strong: true),
      (text: ' Sort My List your way.', strong: false),
    ]);
  });

  test('older plain text keeps its lines and its marks become bullets', () {
    expect(
      _read(
        "What's new\r\n\r\n• Faster start\r\n• Fixes\r\n\r\nThank you!\r\nSozo",
      ),
      [
        "tagline: What's new",
        'bullet: Faster start',
        'bullet: Fixes',
        'text: Thank you!',
        'text: Sozo',
      ],
    );
    expect(_read('Sozo v3.2.1'), ['text: Sozo v3.2.1']);
    expect(_read('1. Open Sources\n2. Tap Add'), [
      'text: 1. Open Sources',
      'text: 2. Tap Add',
    ]);
    expect(_read('Speed: 5 < 6 & 7 > 3, a*b'), [
      'text: Speed: 5 < 6 & 7 > 3, a*b',
    ]);
  });

  test('HTML is read, not shown', () {
    expect(
      _read(
        '<h3>Sozo 3</h3><p>Bug &amp; speed fixes.<br/>Enjoy</p>'
        '<ul><li><b> Player </b>: no more stalls</li><li>Downloads</li></ul>',
      ),
      [
        'heading: Sozo 3',
        'text: Bug & speed fixes.',
        'text: Enjoy',
        'bullet: Player: no more stalls',
        'bullet: Downloads',
      ],
    );
  });

  test('neither is a release page that was cut off in the middle', () {
    final lines = readReleaseNotes(
      '<!-- banner\nline1: Playback -->\n'
      '<p align="center">\n  <b>Sozo v3.2.1 fixes playback.</b><br/>\n</p>\n'
      '[![Download](https://img/a.png)](https://sozo/dl)\n'
      '---\n'
      '## ▶️ Playback\n'
      '| | |\n|---|---|\n'
      '| 🔌 **Dropped connections** | The player `reconnects`. |\n'
      '- see [the site](https://sozo)\n'
      '- **Cut in the mid',
    );
    expect(lines.map((line) => line.text), [
      'Sozo v3.2.1 fixes playback.',
      '▶️ Playback',
      '🔌 Dropped connections The player reconnects.',
      'see the site',
      'Cut in the mid',
    ]);
  });

  test('a stray sign takes nothing with it', () {
    expect(_read('- Downloads > 2 GB\n- Starts in <a second\n- Cut <a hre'), [
      'bullet: Downloads > 2 GB',
      'bullet: Starts in <a second',
      'bullet: Cut',
    ]);
  });

  test('a bullet wrapped onto a second line is one bullet', () {
    expect(_read('- **Folders** in\n  My List\n- Next'), [
      'bullet: Folders in My List',
      'bullet: Next',
    ]);
  });
}
