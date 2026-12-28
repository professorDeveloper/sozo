/// [text] as somebody types it when looking for it: lower case, without
/// accents, vowel marks or apostrophes, words apart by one space.
///
/// For finding things in a list on the device. Titles from sources are
/// compared by TitleMatch, which answers a different question.
String searchFold(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    if (_dropped(rune)) continue;
    final char = String.fromCharCode(rune);
    out.write(_folds[char] ?? char);
  }
  return out.toString().replaceAll(_separators, ' ').trim();
}

/// Whether every word of [query] is in [text]. Both already folded.
///
/// A word shorter than three letters has to start a word: "op" inside
/// "stop" is not what anybody meant. Scripts written without spaces have no
/// word starts to go by.
bool searchFoldMatches(String text, String query) {
  if (query.isEmpty) return false;
  for (final word in query.split(' ')) {
    final found = word.length < 3 && _spaced.hasMatch(word)
        ? ' $text'.contains(' $word')
        : text.contains(word);
    if (!found) return false;
  }
  return true;
}

final RegExp _separators = RegExp(r'[^\p{L}\p{N}\p{M}]+', unicode: true);
final RegExp _spaced = RegExp(
  r'^[\p{Script=Latin}\p{Script=Cyrillic}\p{Script=Arabic}\p{N}]+$',
  unicode: true,
);

/// Combining accents, Arabic vowel marks and tatweel, and the apostrophes
/// Uzbek is written with ("o‘", "oʻ", "o'").
bool _dropped(int rune) =>
    (rune >= 0x0300 && rune <= 0x036F) ||
    (rune >= 0x064B && rune <= 0x0652) ||
    rune == 0x0640 ||
    const {0x27, 0x60, 0xB4, 0x2018, 0x2019, 0x02BB, 0x02BC}.contains(rune);

final Map<String, String> _folds = {
  for (final MapEntry(:key, :value) in const {
    'a': 'àáâãäåāăą',
    'c': 'çćčĉ',
    'd': 'ďđð',
    'e': 'èéêëēĕėęě',
    'g': 'ğĝģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįı',
    'k': 'ķ',
    'l': 'ĺļľł',
    'n': 'ñńņň',
    'o': 'òóôõöøōŏő',
    'r': 'ŕřŗ',
    's': 'śŝşšș',
    't': 'ţťț',
    'u': 'ùúûüũūŭůűų',
    'y': 'ýÿ',
    'z': 'źżž',
    'ss': 'ß',
    'ae': 'æ',
    'oe': 'œ',
    'е': 'ё',
    'ا': 'أإآٱ',
    'ي': 'ىئ',
    'ه': 'ة',
    'و': 'ؤ',
  }.entries)
    for (final rune in value.runes) String.fromCharCode(rune): key,
};
