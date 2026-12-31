import 'package:markdown/markdown.dart' as md;

enum NoteKind { tagline, heading, bullet, text }

typedef NoteSpan = ({String text, bool strong});

class NoteLine {
  const NoteLine(this.kind, this.spans, {this.apart = false});

  final NoteKind kind;
  final List<NoteSpan> spans;

  /// Whether an empty line stood before it.
  final bool apart;

  String get text => spans.map((span) => span.text).join();
}

final _comment = RegExp(r'<!--.*?(?:-->|$)', dotAll: true);
final _tag = RegExp(r'</?[a-zA-Z](?:[^<>]*>|[^<>\n]*$)');
final _nothing = RegExp(r'^[\s|:*_`~=-]*$');
final _heading = RegExp(r'^#{1,6}\s+(.*?)[\s#]*$');
final _bullet = RegExp(r'^[-*+•·–—●▪◦‣✓✔►]\s+(.+)$');
final _cells = RegExp(r'^\|(.+)\|$');

/// What a release says about itself, line by line and without markup.
///
/// New releases send a tagline, an empty line and `- **Lead** rest` lines.
/// Older ones sent plain text, HTML or a cut piece of a Markdown page.
List<NoteLine> readReleaseNotes(String raw) {
  final lines = <NoteLine>[];
  var apart = false;
  void add(NoteKind kind, String text) {
    final spans = _spans(text);
    if (spans.isEmpty) return;
    lines.add(NoteLine(kind, spans, apart: apart && lines.isNotEmpty));
    apart = false;
  }

  for (final line in _plainHtml(raw.replaceAll('\r', '')).split('\n')) {
    final text = line.trim().replaceFirst(RegExp(r'^>\s*'), '');
    if (_nothing.hasMatch(text)) {
      apart = true;
    } else if (_heading.firstMatch(text) case final match?) {
      add(NoteKind.heading, match[1]!);
    } else if (_bullet.firstMatch(text) case final match?) {
      add(NoteKind.bullet, match[1]!);
    } else if (_cells.firstMatch(text) case final match?) {
      final cells = match[1]!.split('|').map((cell) => cell.trim());
      add(NoteKind.bullet, cells.where((cell) => cell.isNotEmpty).join(' '));
    } else if (!apart &&
        line.startsWith(RegExp(r'\s')) &&
        lines.lastOrNull?.kind == NoteKind.bullet) {
      lines.last.spans.addAll(_spans(' $text'));
    } else {
      add(NoteKind.text, text);
    }
  }

  if (lines.length > 1 &&
      lines.first.kind == NoteKind.text &&
      lines.first.text.length <= 140 &&
      (lines[1].apart || lines[1].kind != NoteKind.text)) {
    lines[0] = NoteLine(NoteKind.tagline, lines.first.spans);
  }
  return lines;
}

String _plainHtml(String text) => text
    .replaceAll(_comment, '')
    .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
    .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '\n- ')
    .replaceAll(RegExp(r'<h[1-6][^>]*>', caseSensitive: false), '\n\n## ')
    .replaceAll(
      RegExp(r'</(?:p|div|h[1-6]|ul|ol|table)>', caseSensitive: false),
      '\n\n',
    )
    .replaceAllMapped(
      RegExp(
        r'<(b|strong)>\s*(.*?)\s*</\1>',
        caseSensitive: false,
        dotAll: true,
      ),
      (match) => '**${match[2]}**',
    )
    .replaceAll(_tag, '');

List<NoteSpan> _spans(String text) {
  final spans = <NoteSpan>[];
  void walk(List<md.Node> nodes, bool strong) {
    for (final node in nodes) {
      if (node is md.Element) {
        walk(node.children ?? const [], strong || node.tag == 'strong');
      } else {
        // The server cuts long notes, and may leave half a pair behind.
        final words = node.textContent.replaceAll('**', '');
        if (words.isNotEmpty) spans.add((text: words, strong: strong));
      }
    }
  }

  walk(
    md.Document(
      encodeHtml: false,
      extensionSet: md.ExtensionSet.gitHubWeb,
    ).parseInline(text),
    false,
  );
  return spans.every((span) => span.text.trim().isEmpty) ? [] : spans;
}
