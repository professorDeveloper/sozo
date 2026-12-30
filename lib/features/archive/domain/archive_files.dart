import 'package:soplay/core/js/js_value.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';
import 'package:soplay/features/archive/domain/archive_text.dart';

/// One file of an item, from the `files` list of its metadata.
class ArchiveFile {
  ArchiveFile._(this.name, this.format, Map<String, dynamic> raw)
    : title = jsonText(raw['title']) ?? '',
      size = jsonInt(raw['size']) ?? 0,
      width = jsonInt(raw['width']) ?? 0,
      height = jsonInt(raw['height']) ?? 0,
      length = ArchiveItem.durationFrom(jsonText(raw['length']));

  static ArchiveFile? tryParse(Map<String, dynamic> raw) {
    final name = jsonText(raw['name']);
    if (name == null || '${raw['private']}' == 'true') return null;
    return ArchiveFile._(
      name,
      (jsonText(raw['format']) ?? '').toLowerCase(),
      raw,
    );
  }

  final String name;
  final String format;
  final String title;
  final int size;
  final int width;
  final int height;
  final Duration? length;

  String get extension => name.contains('.')
      ? name.substring(name.lastIndexOf('.') + 1).toLowerCase()
      : '';

  /// The name without folders and extension.
  String get stem {
    final base = name.substring(name.lastIndexOf('/') + 1);
    final dot = base.lastIndexOf('.');
    return dot > 0 ? base.substring(0, dot) : base;
  }

  /// The one container every player here opens. The Archive makes an H.264 MP4
  /// of almost everything uploaded in another.
  bool get plays => extension == 'mp4' || extension == 'm4v';

  int get _trust => switch (format) {
    final f when f.contains('h.264') => 3,
    'mpeg4' => 2,
    // Often MPEG-4 Part 2, which Apple's player refuses.
    'hires mpeg4' => 0,
    _ => 1,
  };

  static const List<int> _steps = [144, 240, 360, 480, 720, 1080, 1440, 2160];

  /// A scope film 1920 wide is 1080p though only 804 lines are left of it.
  int get lines {
    final full = [height, width * 9 ~/ 16].reduce((a, b) => a > b ? a : b);
    if (full <= 0) return format.contains('512kb') ? 240 : 0;
    return _steps.lastWhere(
      (s) => s <= full * 1.05,
      orElse: () => _steps.first,
    );
  }

  double get megabitsPerSecond {
    final seconds = length?.inSeconds ?? 0;
    return seconds <= 0 ? 0 : size * 8 / seconds / 1000000;
  }
}

/// One film, or one part of an item that holds several.
class ArchivePart {
  ArchivePart(this.key, this.qualities);

  /// What the files of this part share in their names.
  final String key;

  /// Best first, one per height.
  final List<ArchiveFile> qualities;

  Duration? get length => qualities
      .map((f) => f.length)
      .nonNulls
      .fold<Duration?>(null, (a, b) => a == null || b > a ? b : a);

  /// What to start with: the sharpest one the Archive's own servers can keep
  /// up with.
  ArchiveFile get preferred => qualities.firstWhere(
    (f) => f.lines <= 1080 && f.megabitsPerSecond <= 5,
    orElse: () => qualities.last,
  );
}

/// Which of an item's files are the film.
///
/// An item often holds the same film five times over, and sometimes twelve
/// chapters of a serial. Both are just lists of files, told apart by names and
/// running times.
abstract final class ArchiveFiles {
  static List<ArchiveFile> parse(Object? files) => [
    for (final raw in jsonMaps(files)) ?ArchiveFile.tryParse(raw),
  ];

  static final RegExp _aside = RegExp(
    r'(?:^|[\s._-])(?:sample|trailers?|preview|teaser|promo|extras?|bonus|menu|'
    r'making[\s._-]?of|outtakes?|commentary|thumbs?)(?:[\s._-]|\d|$)',
    caseSensitive: false,
  );

  /// Pieces of a DVD: VTS_01_1 and the like, and the menus beside them.
  static final RegExp _disc = RegExp(
    r'^(?:VTS_\d\d_\d+|VIDEO_TS)',
    caseSensitive: false,
  );

  static final RegExp _encoding = RegExp(
    r'(?:^|[\s._()\[\]-])(?:\d+\s?kb(?:ps)?|\d{3,4}[pi]|\d{3,4}x\d{3,4}|'
    r'320|480|512|640|720|1024|1080|1280|1440|2048|2160|3840|4096|[248]k|'
    r'128|256|'
    r'edit|ia|hd|sd|hq|uhd|hdr|large|medium|small|low|high|mobile|ipod|'
    r'stereo|surround|5\.1|mono|h\.?26[45]|x26[45]|xvid|divx|mpe?g[124]?|mp4|'
    r'avi|mkv|dvd|dvdrip|bluray|ntsc|pal|final|web|vbr)(?=$|[\s._()\[\]-])',
    caseSensitive: false,
  );

  static String _keyOf(ArchiveFile f) => _keyOfStem(f.stem);

  static String _keyOfStem(String stem) {
    var s = stem;
    for (var before = ''; before != s;) {
      before = s;
      s = s.replaceAll(_encoding, ' ');
    }
    final key = ArchiveText.key(s);
    return key.isEmpty ? ArchiveText.key(stem) : key;
  }

  static bool _near(Duration a, Duration b, double share) {
    final longer = a > b ? a : b;
    return (a - b).abs().inMilliseconds <= longer.inMilliseconds * share;
  }

  static final RegExp _digits = RegExp(r'\d+');
  static final RegExp _upToNumber = RegExp(r'^(\D*)(\d{1,3})(?!\d)');

  /// "part 1" and "part 2", the same name with another number in it, or
  /// "chapter 1 the trap" and "chapter 2 the chase".
  static bool _numbered(String a, String b) {
    if (a == b) return false;
    final x = _upToNumber.firstMatch(a), y = _upToNumber.firstMatch(b);
    if (x != null && y != null && x[1] == y[1] && x[2] != y[2]) return true;
    return _digits.hasMatch(a) &&
        a.replaceAll(_digits, '#') == b.replaceAll(_digits, '#');
  }

  static final RegExp _numbering = RegExp(
    r'^(?:part|pt|vol|volume|reel|dis[ck]|cd|chapter|episode|\d{1,3}|[ivx]+|'
    r'one|two|three|four|first|second|third|fourth)$',
  );

  /// One name inside the other, with nothing left over that counts parts:
  /// "strange woman" and "strange woman 1946".
  static bool _sameFilm(String a, String b) {
    if (ArchiveText.sameName(a, b)) return true;
    final short = a.length < b.length ? a : b;
    final long = identical(short, a) ? b : a;
    if (!' $long '.contains(' $short ')) return false;
    return !' $long '
        .replaceFirst(' $short ', ' ')
        .trim()
        .split(' ')
        .any(_numbering.hasMatch);
  }

  static List<ArchivePart> parts(List<ArchiveFile> files) {
    final playable = files.where((f) => f.plays && f.size > 0).toList();
    final films = playable
        .where((f) => !_aside.hasMatch(f.stem) && !_aside.hasMatch(f.title))
        .toList();
    var pool = films.isEmpty ? playable : films;
    if (pool.any((f) => !_disc.hasMatch(f.stem))) {
      pool = pool.where((f) => !_disc.hasMatch(f.stem)).toList();
    }

    final groups = <String, List<ArchiveFile>>{};
    for (final f in pool) {
      groups.putIfAbsent(_keyOf(f), () => []).add(f);
    }
    if (groups.isEmpty) return const [];
    final parts =
        [
          for (final e in groups.entries)
            ArchivePart(e.key, _qualities(e.value)),
        ]..sort((a, b) {
          final byName = ArchiveText.naturalCompare(
            a.qualities.first.name,
            b.qualities.first.name,
          );
          return byName != 0 ? byName : a.key.compareTo(b.key);
        });
    if (parts.length == 1) return parts;

    final longest = parts.reduce(
      (a, b) =>
          (b.length ?? Duration.zero) > (a.length ?? Duration.zero) ? b : a,
    );
    final whole = longest.length;
    if (whole == null) return parts;
    final others = [
      for (final p in parts)
        if (!identical(p, longest)) p,
    ];

    // The same film under another name.
    final twins = [
      for (final p in others)
        if (p.length case final l?
            when _near(l, whole, 0.005) && !_numbered(p.key, longest.key))
          p,
    ];
    // The same film from another print, which runs a little shorter. Switching
    // between the two would jump, so only the sharper one stays.
    final prints = [
      for (final p in others)
        if (p.length case final l?
            when whole.inMinutes >= 40 &&
                !twins.contains(p) &&
                _near(l, whole, 0.1) &&
                _sameFilm(p.key, longest.key))
          p,
    ];
    final rest = [
      for (final p in others)
        if (!twins.contains(p) && !prints.contains(p)) p,
    ];
    final hasCopy =
        prints.isNotEmpty || twins.isNotEmpty && whole.inMinutes >= 5;
    final restLength = rest.fold(
      Duration.zero,
      (sum, p) => sum + (p.length ?? Duration.zero),
    );
    final isSum = rest.length > 1 && _near(restLength, whole, 0.03);
    // Next to a copy even a long piece is an extra; without one it may be the
    // short last part of a film.
    final hasOnlyExtras =
        (hasCopy || whole.inMinutes >= 40) &&
        rest.every(
          (p) => (p.length ?? Duration.zero) < whole * (hasCopy ? 0.5 : 0.25),
        );
    if (isSum || hasOnlyExtras) {
      final film = ArchivePart(
        longest.key,
        _qualities([
          ...longest.qualities,
          for (final t in twins) ...t.qualities,
        ]),
      );
      int worth(ArchivePart p) => p.preferred.lines * 10 + p.qualities.length;
      return [prints.fold(film, (a, b) => worth(b) > worth(a) ? b : a)];
    }
    return [
      for (final p in parts)
        if ((p.length ?? whole) >= whole * 0.1) p,
    ];
  }

  static final RegExp _separator = RegExp(r'[\s_.]+');
  static final RegExp _derived = RegExp(r'\.ia$');
  static final RegExp _leadingNumber = RegExp(
    r'^(?:(?:part|chapter|episode|ep|reel)\s*)?\d+\s*[.:)–-]*\s*',
    caseSensitive: false,
  );

  /// Names for [parts], null where the files say nothing but a number.
  static List<String?> names(List<ArchivePart> parts, {required String item}) {
    final titles = [for (final p in parts) p.qualities.first.title];
    final titled =
        titles.toSet().length == parts.length && !titles.contains('');
    final words = [
      for (final p in parts)
        p.qualities.first.stem.replaceFirst(_derived, '').split(_separator),
    ];
    var shared = 0;
    while (words.every(
      (w) =>
          shared < w.length - 1 &&
          w[shared].toLowerCase() == words.first[shared].toLowerCase(),
    )) {
      shared++;
    }
    return [
      for (var i = 0; i < parts.length; i++)
        _name(titled ? titles[i] : words[i].skip(shared).join(' '), item),
    ];
  }

  static String? _name(String text, String item) {
    final name = ArchiveText.title(text.replaceFirst(_leadingNumber, ''));
    final letters = RegExp(r'\p{L}', unicode: true).allMatches(name).length;
    final same = ArchiveText.key(name) == ArchiveText.key(item);
    return letters < 3 || same ? null : name;
  }

  static List<ArchiveFile> _qualities(List<ArchiveFile> files) {
    final longest = files
        .map((f) => f.length)
        .nonNulls
        .fold(Duration.zero, (a, b) => b > a ? b : a);
    final byLines = <int, ArchiveFile>{};
    for (final f in files) {
      // An encoding that broke off in the middle of the film.
      if ((f.length ?? longest) < longest * 0.9) continue;
      final known = byLines[f.lines];
      final better =
          known == null ||
          f._trust > known._trust ||
          f._trust == known._trust && f.size > known.size;
      if (better) byLines[f.lines] = f;
    }
    final out = byLines.values.toList();
    // One that Apple's player may refuse is offered only for want of others.
    if (out.any((f) => f._trust > 0)) out.removeWhere((f) => f._trust == 0);
    return out..sort((a, b) => b.lines.compareTo(a.lines));
  }

  static final RegExp _byMachine = RegExp(
    r'\.(?:asr|autogenerated)$',
    caseSensitive: false,
  );
  static final RegExp _subtitleTail = RegExp(
    r'[._ -](?:([a-z]{2,3})(?:-[a-z]{2,4})?|asr|autogenerated)$',
    caseSensitive: false,
  );

  /// Subtitle files that belong to [part]. With several parts a file has to
  /// carry the part's name; with one, every subtitle in the item is its own.
  static List<ArchiveSubtitle> subtitles(
    List<ArchiveFile> files,
    ArchivePart part, {
    required bool only,
  }) {
    final stems = {for (final f in part.qualities) f.stem.toLowerCase()};
    final out = <String, ArchiveSubtitle>{};
    for (final f in files) {
      if (f.extension != 'srt' && f.extension != 'vtt') continue;
      final automatic = _byMachine.hasMatch(f.stem);
      final tail = _subtitleTail.firstMatch(f.stem);
      final base = tail == null ? f.stem : f.stem.substring(0, tail.start);
      final own =
          stems.contains(base.toLowerCase()) ||
          stems.contains(f.stem.toLowerCase()) ||
          _keyOfStem(base) == part.key;
      if (!own && (!only || automatic)) continue;
      final language = automatic ? null : tail?[1]?.toLowerCase();
      final key = automatic ? 'asr' : language ?? base.toLowerCase();
      if (out[key]?.file.extension == 'srt') continue;
      out[key] = ArchiveSubtitle(f, language: language, automatic: automatic);
    }
    return out.values.toList()
      ..sort((a, b) => (a.automatic ? 1 : 0).compareTo(b.automatic ? 1 : 0));
  }
}

class ArchiveSubtitle {
  const ArchiveSubtitle(this.file, {this.language, required this.automatic});

  final ArchiveFile file;
  final String? language;

  /// Made by a machine from the sound, by the Archive itself.
  final bool automatic;
}
