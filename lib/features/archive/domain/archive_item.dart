import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/archive/domain/archive_text.dart';

/// One upload, read from a search answer or from an item's own metadata. The
/// two name the same fields, and in both a field can be text, a number, a list
/// or missing.
class ArchiveItem {
  ArchiveItem(this._raw);

  final Map<String, dynamic> _raw;

  static final RegExp _validId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,199}$');

  /// The identifier in an address of the Archive, or [text] itself when it is
  /// one. Null for anything else.
  static String? identifierOf(String text) {
    final value = text.trim();
    if (_validId.hasMatch(value)) return value;
    final uri = Uri.tryParse(value);
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) {
      return null;
    }
    if (uri.host != 'archive.org' && uri.host != 'www.archive.org') return null;
    final parts = uri.pathSegments;
    if (parts.length < 2 ||
        !const {'details', 'download', 'embed'}.contains(parts.first)) {
      return null;
    }
    return _validId.hasMatch(parts[1]) ? parts[1] : null;
  }

  List<String> texts(String field) {
    final value = _raw[field];
    return [
      for (final v in value is List ? value : [value]) ?jsonText(v),
    ];
  }

  String? text(String field) => texts(field).firstOrNull;

  String get identifier => text('identifier') ?? '';
  String get rawTitle => text('title') ?? '';
  String get title {
    final cleaned = ArchiveText.title(rawTitle, year: year);
    return cleaned.isEmpty ? identifier : cleaned;
  }

  String get description => ArchiveText.plain(texts('description').join('\n'));

  String get licence => (text('licenseurl') ?? '').toLowerCase();
  String? get mediatype => text('mediatype');
  bool get isRestricted => '${_raw['access-restricted-item']}'.contains('true');
  Set<String> get collections => texts('collection').toSet();

  /// When the Archive took it in. Unlike the rest, the uploader cannot set it.
  DateTime? get uploadedAt {
    final value = text('publicdate');
    return value == null ? null : DateTime.tryParse(value);
  }

  static final RegExp _yearIn = RegExp(r'(?<!\d)(1[89]\d\d|20\d\d)(?!\d)');
  static final RegExp _yearInBrackets = RegExp(r'[(\[](1[89]\d\d|20\d\d)[)\]]');

  static int? _firstYear(Iterable<String> values) {
    for (final v in values) {
      final m = _yearIn.firstMatch(v);
      if (m != null) return int.parse(m[1]!);
    }
    return null;
  }

  int? get year =>
      _firstYear(texts('year')) ?? _firstYear(texts('date')) ?? _yearInTitle;

  int? get _yearInTitle {
    final m = _yearInBrackets.firstMatch(rawTitle);
    return m == null ? null : int.parse(m[1]!);
  }

  /// The latest year any field names. An upload that calls itself both 1936
  /// and 1996 is judged as the newer one.
  int? get latestYear {
    final years = [
      for (final v in [...texts('year'), ...texts('date')])
        for (final m in _yearIn.allMatches(v)) int.parse(m[1]!),
      ?_yearInTitle,
    ];
    return years.isEmpty ? null : years.reduce((a, b) => a > b ? a : b);
  }

  /// Subjects come as a list, or as one line with `;` or `,` in it.
  List<String> get subjects {
    final all = texts('subject');
    final parts = [
      for (final s in all)
        ...s.contains(';')
            ? s.split(';')
            : all.length == 1 && s.contains(',')
            ? s.split(',')
            : [s],
    ];
    return [
      for (final p in parts)
        if (ArchiveText.plain(p) case final s when s.isNotEmpty) s,
    ];
  }

  static const Set<String> _notGenres = {
    'pdmovies',
    'public domain',
    'gen x',
    'genx',
    'movie',
    'movies',
    'film',
    'films',
    'feature film',
    'feature films',
    'video',
    'avi',
    'need keyword',
    'need meta',
  };

  /// The few subjects short enough to read as genres.
  List<String> get genres {
    final own = ArchiveText.key(title);
    final seen = <String>{};
    final out = <String>[];
    for (final s in subjects) {
      final key = ArchiveText.key(s);
      if (s.length > 26 || key.isEmpty || key == own) continue;
      if (_notGenres.contains(key) || _yearIn.hasMatch(s)) continue;
      if (!seen.add(key)) continue;
      out.add('${s[0].toUpperCase()}${s.substring(1)}');
      if (out.length == 6) break;
    }
    return out;
  }

  /// Who made it. In these two collections `creator` is the company that paid.
  String? get maker {
    final byCompany =
        collections.contains('prelinger') ||
        collections.contains('universal_newsreels');
    for (final field in ['director', if (!byCompany) 'creator']) {
      final names = [
        for (final n in texts(field))
          if (ArchiveText.plain(n) case final s
              when s.isNotEmpty && s.length <= 80)
            s,
      ];
      if (names.isNotEmpty) return names.toSet().take(3).join(', ');
    }
    return null;
  }

  static final RegExp _clock = RegExp(
    r'^(?:(\d{1,2}):)?(\d{1,3}):(\d{2})(?:\.\d+)?$',
  );
  static final RegExp _hours = RegExp(
    r'(\d{1,2})\s*(?:h|hr|hrs|hours?)\b',
    caseSensitive: false,
  );
  static final RegExp _minutes = RegExp(
    r'(\d{1,3})\s*(?:m|mn|mins?|minutes?)\b',
    caseSensitive: false,
  );

  /// "1:31:44", "91:44", "78 min.", "1 hr 20 min" or plain seconds.
  static Duration? durationFrom(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return null;
    final clock = _clock.firstMatch(text);
    if (clock != null) {
      return Duration(
        hours: int.parse(clock[1] ?? '0'),
        minutes: int.parse(clock[2]!),
        seconds: int.parse(clock[3]!),
      );
    }
    final seconds = double.tryParse(text);
    if (seconds != null && seconds.isFinite && seconds > 0) {
      return Duration(milliseconds: (seconds * 1000).round());
    }
    final h = _hours.firstMatch(text)?[1];
    final m = _minutes.firstMatch(text)?[1];
    if (h == null && m == null) return null;
    return Duration(hours: int.parse(h ?? '0'), minutes: int.parse(m ?? '0'));
  }

  /// The metadata's own `runtime`. A bare number there means minutes.
  Duration? get runtime {
    final value = text('runtime');
    final bare = value == null ? null : int.tryParse(value);
    return bare != null && bare > 0
        ? Duration(minutes: bare)
        : durationFrom(value);
  }
}
