/// Turning what uploaders typed into something to show on a page.
abstract final class ArchiveText {
  static const Map<String, String> _entities = {
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'ndash': '–',
    'mdash': '—',
    'hellip': '…',
    'lsquo': '‘',
    'rsquo': '’',
    'ldquo': '“',
    'rdquo': '”',
    'bull': '•',
    'middot': '·',
    'copy': '©',
    'eacute': 'é',
    'egrave': 'è',
    'agrave': 'à',
    'ouml': 'ö',
    'uuml': 'ü',
    'auml': 'ä',
  };

  static final RegExp _entity = RegExp(
    r'&(?:#(\d{1,7})|#[xX]([0-9a-fA-F]{1,6})|([a-zA-Z]{2,8}));',
  );

  static String unescape(String text) => !text.contains('&')
      ? text
      : text.replaceAllMapped(_entity, (m) {
          final named = m[3];
          if (named != null) return _entities[named.toLowerCase()] ?? m[0]!;
          final code = m[1] != null
              ? int.tryParse(m[1]!)
              : int.tryParse(m[2]!, radix: 16);
          final printable =
              code != null &&
              code >= 0x20 &&
              code <= 0x10FFFF &&
              (code < 0xD800 || code > 0xDFFF);
          return printable ? String.fromCharCode(code) : ' ';
        });

  static final RegExp _hidden = RegExp(
    r'<(script|style)\b[^>]*>.*?</\1\s*>|<!--.*?-->',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _break = RegExp(
    r'<\s*(?:br|/?p|/?div|/?li|/?ul|/?ol|/?tr|/?h[1-6]|hr|/?blockquote)\b[^>]*>',
    caseSensitive: false,
  );
  static final RegExp _tag = RegExp(r'</?[a-zA-Z][^>]*>');
  static final RegExp _spaces = RegExp(r'[ \t\u00a0]+');

  static String plain(String html) {
    final text = unescape(
      html
          .replaceAll(_hidden, ' ')
          .replaceAll(_break, '\n')
          .replaceAll(_tag, ''),
    ).replaceAll(_tag, '').replaceAll('\r', '\n');
    final lines = [
      for (final l in text.split('\n')) l.replaceAll(_spaces, ' ').trim(),
    ];
    return lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  static const String _tech =
      r'(?:\d{3,4}[pi]|[248]k|uhd|hd|hq|(?:full|ultra)\s+hd|'
      r'dvd\s+quality|dvd|dvd[\s-]?rip|blu-?ray|bd-?rip|web-?rip|'
      r'[xh]\.?26[45]|xvid|divx|mp4|avi|mkv|mpe?g|ogv|ipod|'
      r'full\s+(?:movie|film|length)|blender\s+open\s+movie|open\s+movie)';

  /// Words of real titles too, so they count only in brackets or after a dash.
  static const String _note =
      r'(?:public\s+domain|restored|remastered|digitally|upscaled|clearer|'
      r'high\s+quality|good\s+quality|better\s+(?:quality|version|copy)|'
      r'complete\s+(?:movie|film)|full\s+feature)';

  static const String _aside =
      r'(?:complete|full|silent|black\s+and\s+white|b\s*&\s*w|b/w|version|video|film|'
      r'movie|feature|uncut|quality|copy|new|clear|and|in|with|the|&|\+)';

  static const String _year = r'(?:1[89]|20)\d\d';

  static final RegExp _junkInBrackets = RegExp(
    '^(?:(?:$_tech|$_note|$_aside|$_year)[\\s,;:/.|-]*)+\$',
    caseSensitive: false,
  );
  static final RegExp _brackets = RegExp(r'\s*[\[({]([^\[\](){}]*)[\])}]');
  static final RegExp _junkAtEnd = RegExp(
    '(?:[\\s,;:|–—-]+$_tech|\\s*[,;:|–—-]\\s*$_note)\$',
    caseSensitive: false,
  );
  static final RegExp _date = RegExp(
    r'\s*[,.]?\s*\(?\b(?:1[89]|20)\d\d[/-]\d\d[/-]\d\d\b\)?\s*,?',
  );
  static final RegExp _articleLast = RegExp(
    r'^([^,()]+?|.+(?=,\s*\w+$))\s*,\s*'
    r'(the|an?|le|la|les|der|die|das|el)(?=\s*(?:[(:\[]|$))',
    caseSensitive: false,
  );
  static final RegExp _keepsYear = RegExp(
    r'\b(?:of|in|from|to|until|since|circa|the|class|for|at|and|year)$',
    caseSensitive: false,
  );

  /// The title without the notes people add to a file name, and without the
  /// [year], which has a place of its own on the page.
  static String title(String raw, {int? year}) {
    var t = unescape(raw).replaceAll(_tag, '');
    if (!t.trim().contains(' ')) t = t.replaceAll('_', ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    final original = t;

    t = t.replaceAll(_date, ' ').trim();
    t = t
        .replaceAllMapped(
          _brackets,
          (m) => m[1]!.length <= 60 && _junkInBrackets.hasMatch(m[1]!.trim())
              ? ' '
              : m[0]!,
        )
        .trim();
    // The Archive's own cataloguers put a title they made up in brackets.
    t = t.replaceFirstMapped(RegExp(r'^\[([^\[\]]+)\]?'), (m) => m[1]!).trim();
    final quoted = RegExp(r'^"([^"]+)"$|^“([^”]+)”$').firstMatch(t);
    if (quoted != null) t = (quoted[1] ?? quoted[2])!.trim();
    for (var before = ''; before != t;) {
      before = t;
      t = t.replaceFirst(_junkAtEnd, '').trimRight();
      if (year != null) {
        final head = RegExp('^(.+?)[\\s,;:–—-]+$year\$').firstMatch(t)?[1];
        if (head != null && !_keepsYear.hasMatch(head)) t = head;
      }
      t = t.replaceFirst(RegExp(r'[\s,;:|–—_-]+$'), '');
    }
    t = t.replaceFirstMapped(_articleLast, (m) {
      final article = m[2]!;
      return '${article[0].toUpperCase()}${article.substring(1)} ${m[1]}';
    });
    t = t
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAllMapped(RegExp(r'\s+([,;:!?)\]])'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'([(\[])\s+'), (m) => m[1]!)
        .replaceAllMapped(RegExp(r'"\s*([^"]+?)\s*"'), (m) => '"${m[1]}"')
        .replaceFirst(RegExp(r'^[\s,;:|–—-]+'), '')
        .trim();
    return RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(t) ? t : original;
  }

  static const Map<String, String> _plainLetters = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'æ': 'ae', //
    'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i',
    'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o',
    'ö': 'o', 'ø': 'o', 'œ': 'oe', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u',
    'ý': 'y', 'ß': 'ss',
  };

  /// A title for comparing: no case, accents, punctuation or leading article.
  static String key(String title) {
    final lower = title.toLowerCase().replaceAll(RegExp("['’`‘]"), '');
    final out = StringBuffer();
    for (final r in lower.runes) {
      final c = String.fromCharCode(r);
      out.write(_plainLetters[c] ?? c);
    }
    return out
        .toString()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim()
        .replaceFirst(RegExp(r'^(?:the|an?) '), '');
  }

  /// Whether two [key]s differ in nothing but where the spaces are.
  static bool sameName(String a, String b) =>
      a.replaceAll(' ', '') == b.replaceAll(' ', '');

  static final RegExp _chunk = RegExp(r'\d+|\D+');

  /// "2" before "10".
  static int naturalCompare(String a, String b) {
    final x = _chunk.allMatches(a.toLowerCase()).toList();
    final y = _chunk.allMatches(b.toLowerCase()).toList();
    for (var i = 0; i < x.length && i < y.length; i++) {
      final p = x[i][0]!, q = y[i][0]!;
      final m = BigInt.tryParse(p), n = BigInt.tryParse(q);
      final c = m != null && n != null ? m.compareTo(n) : p.compareTo(q);
      if (c != 0) return c;
    }
    return x.length.compareTo(y.length);
  }
}
