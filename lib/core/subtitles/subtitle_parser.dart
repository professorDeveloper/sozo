import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:video_player/video_player.dart';

/// Why a subtitle file could not be turned into cues. The player maps each of
/// these onto its own message — the old code swallowed every failure and still
/// toasted "Subtitle loaded".
enum SubtitleParseFailure {
  /// Download succeeded but the body was empty (or whitespace only).
  empty,

  /// A .zip / .rar container. We cannot unpack these without a new dependency.
  archive,

  /// An HTML page served with status 200 — usually a captcha or an error page.
  html,

  /// Recognisable as a subtitle container we do not support.
  unsupportedFormat,

  /// The format was understood but the parser produced zero cues.
  noCues,
}

/// Either a non-empty, start-sorted list of cues or a [SubtitleParseFailure].
class SubtitleParseResult {
  const SubtitleParseResult.success(this.captions) : failure = null;
  const SubtitleParseResult.failed(SubtitleParseFailure this.failure)
    : captions = const [];

  final List<Caption> captions;
  final SubtitleParseFailure? failure;

  bool get isSuccess => failure == null && captions.isNotEmpty;
}

/// Turns the raw bytes of a downloaded subtitle into cues.
///
/// This exists because handing the bytes straight to video_player's
/// [SubRipCaptionFile] loses most real-world files: its block reader `break`s
/// (not `continue`s) on the first malformed block, so a single empty-bodied cue
/// or one stray blank line truncates the whole rest of the file, and its
/// timestamp regex is `\d\d:\d\d:\d\d,\d\d\d` so single-digit hours drop every
/// cue. We sniff the container, decode the text with the right codec, and
/// re-emit canonical SubRip before parsing.
///
/// [charset] is whatever the response said it was — a bare encoding name or a
/// whole `Content-Type` — and it is believed before anything is guessed from
/// the bytes.
SubtitleParseResult parseSubtitleBytes(
  List<int> bytes, {
  String url = '',
  String declaredFormat = '',
  String charset = '',
}) {
  if (bytes.isEmpty) {
    return const SubtitleParseResult.failed(SubtitleParseFailure.empty);
  }

  // gzip — transparently unwrap and re-run on the payload.
  if (bytes.length > 2 && bytes[0] == 0x1F && bytes[1] == 0x8B) {
    try {
      return parseSubtitleBytes(
        gzip.decode(bytes),
        url: url,
        declaredFormat: declaredFormat,
        charset: charset,
      );
    } catch (_) {
      return const SubtitleParseResult.failed(SubtitleParseFailure.archive);
    }
  }
  // 'PK' (zip) and 'Rar!' — real containers, not text.
  if (bytes.length > 4 &&
      ((bytes[0] == 0x50 && bytes[1] == 0x4B) ||
          (bytes[0] == 0x52 &&
              bytes[1] == 0x61 &&
              bytes[2] == 0x72 &&
              bytes[3] == 0x21))) {
    return const SubtitleParseResult.failed(SubtitleParseFailure.archive);
  }

  final text = decodeSubtitleBytes(bytes, charset: charset);
  return parseSubtitleText(text, url: url, declaredFormat: declaredFormat);
}

/// Above this many bytes a file is read beside the picture, not in the same
/// breath as it: a styled track of a few megabytes froze the player.
const int kSubtitleIsolateBytes = 64 * 1024;

/// [parseSubtitleBytes], without holding up the screen over a large file.
Future<SubtitleParseResult> parseSubtitleFile(
  List<int> bytes, {
  String url = '',
  String declaredFormat = '',
}) async {
  SubtitleParseResult parse() =>
      parseSubtitleBytes(bytes, url: url, declaredFormat: declaredFormat);
  return bytes.length < kSubtitleIsolateBytes ? parse() : Isolate.run(parse);
}

/// Same as [parseSubtitleBytes] once the bytes are already text.
SubtitleParseResult parseSubtitleText(
  String raw, {
  String url = '',
  String declaredFormat = '',
}) {
  final text = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final trimmed = text.trimLeft();
  if (trimmed.isEmpty) {
    return const SubtitleParseResult.failed(SubtitleParseFailure.empty);
  }

  final head = trimmed.length > 600 ? trimmed.substring(0, 600) : trimmed;
  final lowerHead = head.toLowerCase();
  if (lowerHead.startsWith('<!doctype html') ||
      lowerHead.startsWith('<html') ||
      (trimmed.startsWith('<') && lowerHead.contains('<body'))) {
    return const SubtitleParseResult.failed(SubtitleParseFailure.html);
  }

  final format = declaredFormat.trim().toUpperCase();
  final isVtt =
      trimmed.startsWith('WEBVTT') ||
      (format == 'VTT' && !lowerHead.contains('dialogue:'));
  final isAss =
      lowerHead.contains('[script info]') ||
      lowerHead.contains('[events]') ||
      lowerHead.contains('dialogue:') ||
      format == 'ASS' ||
      format == 'SSA';

  List<Caption> captions;
  if (isVtt) {
    captions = _sanitize(WebVTTCaptionFile(text).captions);
  } else if (isAss) {
    captions = _sanitize(_parseAss(text));
  } else if (text.contains('-->') ||
      format == 'SRT' ||
      url.toLowerCase().endsWith('.srt')) {
    captions = _sanitize(SubRipCaptionFile(_normalizeSubRip(text)).captions);
  } else if (url.toLowerCase().endsWith('.vtt')) {
    captions = _sanitize(WebVTTCaptionFile(text).captions);
  } else {
    return const SubtitleParseResult.failed(
      SubtitleParseFailure.unsupportedFormat,
    );
  }

  if (captions.isEmpty) {
    return const SubtitleParseResult.failed(SubtitleParseFailure.noCues);
  }
  return SubtitleParseResult.success(captions);
}

/// Drops junk cues and sorts by start time. Nothing in the pipeline sorted
/// before, and the overlay's lookup depends on the order.
List<Caption> _sanitize(List<Caption> input) {
  final out = <Caption>[];
  for (final c in input) {
    if (c.text.trim().isEmpty) continue;
    if (c.end <= c.start) continue;
    out.add(c);
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

// --- SubRip normalisation ---------------------------------------------------

/// Tolerant timing line: optional hours, `,` or `.` as the decimal separator,
/// any amount of whitespace around the arrow, and anything trailing (legacy
/// `X1:100 X2:600 Y1:20 Y2:50` coordinates) simply ignored.
final RegExp _srtTiming = RegExp(
  r'(?:(\d{1,3}):)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})'
  r'\s*-+>\s*'
  r'(?:(\d{1,3}):)?(\d{1,2}):(\d{1,2})[,.](\d{1,3})',
);

final RegExp _onlyDigits = RegExp(r'^\d+$');

/// Rewrites an arbitrary SubRip body into the exact shape video_player's parser
/// accepts: sequential numbering, `HH:MM:SS,mmm --> HH:MM:SS,mmm` timings, a
/// non-empty body, and exactly one blank line between cues.
String _normalizeSubRip(String text) {
  final lines = const LineSplitter().convert(text);

  // Anchor on the timing lines rather than on blank-line separation — blank
  // lines are exactly what the upstream parser mishandles.
  final timingAt = <int>[];
  for (var i = 0; i < lines.length; i++) {
    if (_srtTiming.hasMatch(lines[i])) timingAt.add(i);
  }
  if (timingAt.isEmpty) return '';

  final buf = StringBuffer();
  var number = 0;
  for (var t = 0; t < timingAt.length; t++) {
    final idx = timingAt[t];
    final m = _srtTiming.firstMatch(lines[idx])!;
    final start = _srtStamp(m, 1);
    final end = _srtStamp(m, 5);
    if (end <= start) continue;

    // Body runs to the next timing line, minus that cue's index line and any
    // trailing blanks.
    var stop = t + 1 < timingAt.length ? timingAt[t + 1] : lines.length;
    if (t + 1 < timingAt.length &&
        stop - 1 > idx &&
        _onlyDigits.hasMatch(lines[stop - 1].trim())) {
      stop -= 1;
    }
    final body = <String>[];
    for (var i = idx + 1; i < stop; i++) {
      final line = _stripSubRipMarkup(lines[i]).trimRight();
      if (line.trim().isEmpty) continue;
      body.add(line);
    }
    if (body.isEmpty) continue;

    number += 1;
    buf
      ..writeln(number)
      ..writeln('${_fmtStamp(start)} --> ${_fmtStamp(end)}')
      ..writeln(body.join('\n'))
      ..writeln();
  }
  return buf.toString();
}

final RegExp _htmlTag = RegExp(r'</?[a-zA-Z][^>]*>');

/// SubRip's inline markup — `<i>`, `<b>`, `<font color=…>` — and the ASS
/// position codes fansub SRTs carry (`{\an8}`), none of which the overlay
/// draws. They were shown as typed. WebVTT goes through an HTML parser
/// upstream; SubRip did not.
String _stripSubRipMarkup(String line) => line
    .replaceAll(_htmlTag, '')
    .replaceAll(_assOverride, '')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&');

Duration _srtStamp(RegExpMatch m, int group) {
  final ms = m.group(group + 3)!;
  return Duration(
    hours: int.parse(m.group(group) ?? '0'),
    minutes: int.parse(m.group(group + 1)!),
    seconds: int.parse(m.group(group + 2)!),
    // '5' means 500ms, '05' means 50ms — pad right, not left.
    milliseconds: int.parse(ms.padRight(3, '0')),
  );
}

String _fmtStamp(Duration d) {
  final h = d.inHours.clamp(0, 99).toString().padLeft(2, '0');
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final ms = d.inMilliseconds.remainder(1000).toString().padLeft(3, '0');
  return '$h:$m:$s,$ms';
}

// --- ASS / SSA --------------------------------------------------------------

final RegExp _assOverride = RegExp(r'\{[^}]*\}');

/// An ASS vector drawing: `{\p1}m 0 0 l 100 0 …{\p0}`. With the braces
/// removed, the path's coordinates were drawn on screen as text.
final RegExp _assDrawing = RegExp(
  r'\{[^}]*\\p[1-9][^}]*\}[^{]*(?:\{[^}]*\\p0[^}]*\})?',
);
final RegExp _assStamp = RegExp(
  r'^(\d{1,3}):(\d{1,2}):(\d{1,2})[.,](\d{1,2})$',
);

/// Converts the `Dialogue:` lines of an ASS/SSA script into cues. Feeding these
/// to the SubRip parser throws a FormatException on the very first line.
List<Caption> _parseAss(String text) {
  final lines = const LineSplitter().convert(text);
  var startField = 1;
  var endField = 2;
  var textField = 9;
  final out = <Caption>[];
  var number = 0;

  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.toLowerCase().startsWith('format:') &&
        trimmed.toLowerCase().contains('start')) {
      final fields = trimmed
          .substring(trimmed.indexOf(':') + 1)
          .split(',')
          .map((f) => f.trim().toLowerCase())
          .toList();
      final s = fields.indexOf('start');
      final e = fields.indexOf('end');
      final t = fields.indexOf('text');
      if (s >= 0) startField = s;
      if (e >= 0) endField = e;
      if (t >= 0) textField = t;
      continue;
    }
    if (!trimmed.toLowerCase().startsWith('dialogue:')) continue;

    // `Text` is the last field and may itself contain commas, so split only up
    // to the text column and keep the remainder whole.
    final payload = trimmed.substring(trimmed.indexOf(':') + 1);
    final parts = payload.split(',');
    if (parts.length <= textField ||
        parts.length <= startField ||
        parts.length <= endField) {
      continue;
    }
    final start = _parseAssStamp(parts[startField].trim());
    final end = _parseAssStamp(parts[endField].trim());
    if (start == null || end == null || end <= start) continue;

    final body = parts
        .sublist(textField)
        .join(',')
        .replaceAll(_assDrawing, '')
        .replaceAll(_assOverride, '')
        .replaceAll(r'\N', '\n')
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\h', ' ')
        .trim();
    if (body.isEmpty) continue;

    number += 1;
    out.add(Caption(number: number, start: start, end: end, text: body));
  }
  return out;
}

Duration? _parseAssStamp(String value) {
  final m = _assStamp.firstMatch(value);
  if (m == null) return null;
  return Duration(
    hours: int.parse(m.group(1)!),
    minutes: int.parse(m.group(2)!),
    seconds: int.parse(m.group(3)!),
    // ASS uses centiseconds.
    milliseconds: int.parse(m.group(4)!.padRight(2, '0')) * 10,
  );
}

// --- Text decoding ----------------------------------------------------------

/// Decodes subtitle bytes without trusting Dio, which always runs
/// `utf8.decode(bytes, allowMalformed: true)` and therefore turns every
/// cp1251/latin1 file into a wall of U+FFFD while leaving the ASCII timings
/// intact — the cues load, the text is destroyed.
///
/// The order is evidence first, guesswork last: a byte order mark, then the
/// charset the server declared, then UTF-8 (which validates itself), and only
/// then a sniff of the high bytes. A UTF-16 file used to reach that sniff —
/// its BOM reads as two high bytes above 0xC0, so it was "Cyrillic", and the
/// NUL between every letter left a body the parser found no cues in.
///
/// [charset] accepts a whole `Content-Type` as well as a bare encoding name.
/// An encoding this does not implement is ignored rather than approximated:
/// the sniff below is a better answer than the wrong codepage.
String decodeSubtitleBytes(List<int> bytes, {String charset = ''}) {
  final byBom = _decodeByBom(bytes);
  if (byBom != null) return byBom;
  final declared = _decodeByCharset(bytes, charset);
  if (declared != null) return declared;
  try {
    return utf8.decode(bytes);
  } on FormatException {
    // Arabic before Cyrillic. cp1256 and cp1251 both fill the high bytes, so
    // Arabic passes [_looksCyrillic] outright and a whole subtitle came out as
    // Russian-looking rubbish; [_looksArabic] is the narrower test and has to
    // be asked first.
    if (_looksArabic(bytes)) return _decodeCp1256(bytes);
    return _looksCyrillic(bytes)
        ? _decodeCp1251(bytes)
        : latin1.decode(bytes, allowInvalid: true);
  }
}

/// The text behind a byte order mark, or null when there is none.
///
/// The mark itself is dropped. Dart's [String.trim] does remove U+FEFF, but
/// the format sniff reads `text` as well as its trimmed form, and a file whose
/// first character is invisible is not worth reasoning about twice.
String? _decodeByBom(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return utf8.decode(bytes.sublist(3), allowMalformed: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _decodeUtf16(bytes.sublist(2), littleEndian: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _decodeUtf16(bytes.sublist(2), littleEndian: false);
  }
  return null;
}

/// The text in the encoding [charset] names, or null when it names none this
/// understands.
String? _decodeByCharset(List<int> bytes, String charset) {
  final name = _charsetNameOf(charset);
  if (name.isEmpty) return null;
  switch (name) {
    case 'utf-8':
    case 'utf8':
      // allowMalformed, not the strict decode above: a server that declares
      // UTF-8 and sends one broken byte should still deliver its subtitle.
      return utf8.decode(bytes, allowMalformed: true);
    case 'utf-16':
    case 'utf-16le':
    case 'ucs-2':
      return _decodeUtf16(bytes, littleEndian: true);
    case 'utf-16be':
      return _decodeUtf16(bytes, littleEndian: false);
    case 'windows-1251':
    case 'cp1251':
    case 'x-cp1251':
      return _decodeCp1251(bytes);
    case 'windows-1256':
    case 'cp1256':
    case 'x-cp1256':
      return _decodeCp1256(bytes);
    case 'iso-8859-1':
    case 'latin1':
    case 'us-ascii':
    case 'ascii':
    case 'windows-1252':
    case 'cp1252':
      return latin1.decode(bytes, allowInvalid: true);
  }
  return null;
}

/// The encoding named in [value], lowercased: `charset=` out of a
/// `Content-Type`, or the whole string when it is a bare name.
String _charsetNameOf(String value) {
  final lower = value.trim().toLowerCase();
  if (lower.isEmpty) return '';
  final at = lower.indexOf('charset=');
  if (at < 0) return lower.contains(';') || lower.contains('/') ? '' : lower;
  var name = lower.substring(at + 'charset='.length).trim();
  final end = name.indexOf(';');
  if (end >= 0) name = name.substring(0, end).trim();
  return name.replaceAll('"', '').replaceAll("'", '').trim();
}

/// UTF-16 code units, pairs in the order [littleEndian] says.
///
/// Surrogate pairs need no special handling: a Dart string IS UTF-16, so the
/// units go through as they are.
String _decodeUtf16(List<int> bytes, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < bytes.length; i += 2) {
    final lo = bytes[i] & 0xFF;
    final hi = bytes[i + 1] & 0xFF;
    units.add(littleEndian ? (hi << 8) | lo : (lo << 8) | hi);
  }
  return String.fromCharCodes(units);
}

/// Arabic text in cp1256, told apart from Cyrillic text in cp1251.
///
/// The evidence is what is ABSENT. cp1256 spends fourteen of its high slots on
/// Latin letters and symbols (à, ç, è, é, ê, ë, î, ï, ô, ù, û, ü, ×) that no
/// Arabic sentence contains, and those same bytes are the commonest letters in
/// Russian — о, и, к, л, п, ф, ч, щ, ы, ь among them. A file with plenty of
/// high bytes, none of those, and the rest inside cp1256's Arabic block is
/// Arabic; anything else is left to the Cyrillic test, which is why Hebrew and
/// Greek (whose alphabets do sit in those slots) are not claimed here.
bool _looksArabic(List<int> bytes) {
  var high = 0;
  var arabic = 0;
  var impossible = 0;
  for (final b in bytes) {
    if (b < 0x80) continue;
    high += 1;
    if (_cp1256NonArabic.contains(b)) {
      impossible += 1;
    } else if (_isCp1256Arabic(b)) {
      arabic += 1;
    }
  }
  // Below this a handful of accented Latin letters would decide it, and a
  // wrong guess reads worse than the Off it replaces.
  if (high < 32) return false;
  return impossible / high <= 0.01 && arabic / high >= 0.8;
}

/// cp1256 slots that are a Latin letter or a sign, not Arabic.
const Set<int> _cp1256NonArabic = <int>{
  0xD7, 0xE0, 0xE2, 0xE7, 0xE8, 0xE9, 0xEA, 0xEB, //
  0xEE, 0xEF, 0xF4, 0xF7, 0xF9, 0xFB, 0xFC,
};

/// cp1256 slots that carry a letter or mark of the Arabic block — the Arabic
/// alphabet at 0xC0-0xDF, the letters scattered through 0xE1-0xED and 0xFF,
/// the harakat in 0xF0-0xFA, and the Persian and Urdu additions below 0xC0.
bool _isCp1256Arabic(int b) =>
    (b >= 0xC0 && b <= 0xD6) ||
    (b >= 0xD8 && b <= 0xDF) ||
    const {0xE1, 0xE3, 0xE4, 0xE5, 0xE6, 0xEC, 0xED, 0xFF}.contains(b) ||
    const {0xF0, 0xF1, 0xF2, 0xF3, 0xF5, 0xF6, 0xF8, 0xFA}.contains(b) ||
    const {
      0x81, 0x8A, 0x8D, 0x8E, 0x8F, 0x90, //
      0x98, 0x9A, 0x9F, 0xA1, 0xAA, 0xBA, 0xBF,
    }.contains(b);

/// In cp1251 the Cyrillic alphabet occupies 0xC0-0xFF, so a Russian/Ukrainian
/// file is almost entirely high bytes in that range. Western latin1 text uses
/// high bytes far more sparsely and spreads them across 0xA0-0xFF.
bool _looksCyrillic(List<int> bytes) {
  var high = 0;
  var cyrillic = 0;
  for (final b in bytes) {
    if (b < 0x80) continue;
    high += 1;
    if (b >= 0xC0 || b == 0xA8 || b == 0xB8 || b == 0xB2 || b == 0xB3) {
      cyrillic += 1;
    }
  }
  if (high == 0) return false;
  return cyrillic / high >= 0.6;
}

/// cp1251 0x80-0xBF. 0xC0-0xFF is contiguous (U+0410 + offset) so it is
/// computed instead of tabulated.
const List<int> _cp1251High = <int>[
  0x0402, 0x0403, 0x201A, 0x0453, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x20AC, 0x2030, 0x0409, 0x2039, 0x040A, 0x040C, 0x040B, 0x040F,
  0x0452, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0xFFFD, 0x2122, 0x0459, 0x203A, 0x045A, 0x045C, 0x045B, 0x045F,
  0x00A0, 0x040E, 0x045E, 0x0408, 0x00A4, 0x0490, 0x00A6, 0x00A7,
  0x0401, 0x00A9, 0x0404, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x0407,
  0x00B0, 0x00B1, 0x0406, 0x0456, 0x0491, 0x00B5, 0x00B6, 0x00B7,
  0x0451, 0x2116, 0x0454, 0x00BB, 0x0458, 0x0405, 0x0455, 0x0457,
];

String _decodeCp1251(List<int> bytes) {
  final out = List<int>.filled(bytes.length, 0);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i] & 0xFF;
    if (b < 0x80) {
      out[i] = b;
    } else if (b < 0xC0) {
      out[i] = _cp1251High[b - 0x80];
    } else {
      out[i] = 0x0410 + (b - 0xC0);
    }
  }
  return String.fromCharCodes(out);
}

/// cp1256 0x80-0xFF, tabulated whole: unlike cp1251 the Arabic letters are
/// broken up by Latin ones, so there is no contiguous run to compute.
const List<int> _cp1256High = <int>[
  0x20AC, 0x067E, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0679, 0x2039, 0x0152, 0x0686, 0x0698, 0x0688,
  0x06AF, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
  0x06A9, 0x2122, 0x0691, 0x203A, 0x0153, 0x200C, 0x200D, 0x06BA,
  0x00A0, 0x060C, 0x00A2, 0x00A3, 0x00A4, 0x00A5, 0x00A6, 0x00A7,
  0x00A8, 0x00A9, 0x06BE, 0x00AB, 0x00AC, 0x00AD, 0x00AE, 0x00AF,
  0x00B0, 0x00B1, 0x00B2, 0x00B3, 0x00B4, 0x00B5, 0x00B6, 0x00B7,
  0x00B8, 0x00B9, 0x061B, 0x00BB, 0x00BC, 0x00BD, 0x00BE, 0x061F,
  0x06C1, 0x0621, 0x0622, 0x0623, 0x0624, 0x0625, 0x0626, 0x0627,
  0x0628, 0x0629, 0x062A, 0x062B, 0x062C, 0x062D, 0x062E, 0x062F,
  0x0630, 0x0631, 0x0632, 0x0633, 0x0634, 0x0635, 0x0636, 0x00D7,
  0x0637, 0x0638, 0x0639, 0x063A, 0x0640, 0x0641, 0x0642, 0x0643,
  0x00E0, 0x0644, 0x00E2, 0x0645, 0x0646, 0x0647, 0x0648, 0x00E7,
  0x00E8, 0x00E9, 0x00EA, 0x00EB, 0x0649, 0x064A, 0x00EE, 0x00EF,
  0x064B, 0x064C, 0x064D, 0x064E, 0x00F4, 0x064F, 0x0650, 0x00F7,
  0x0651, 0x00F9, 0x0652, 0x00FB, 0x00FC, 0x200E, 0x200F, 0x06D2,
];

String _decodeCp1256(List<int> bytes) {
  final out = List<int>.filled(bytes.length, 0);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i] & 0xFF;
    out[i] = b < 0x80 ? b : _cp1256High[b - 0x80];
  }
  return String.fromCharCodes(out);
}
