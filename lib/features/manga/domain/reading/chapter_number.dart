import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/manga/domain/reading/chapter_groups.dart';

const String _chapterWord =
    r'(?:chapter|chap|ch|episode|ep|глава|гл|розділ|серия|серія|bob|qism|'
    r'cap[ií]tulo|cap|chapitre|kapitel|hoofdstuk|b[öo]l[üu]m|ch[ươu]+ng)';

/// 34, 34.5, and 34-2 for the second half of 34.
const String _digits = r'(\d+)(?:\.(\d{1,2})|-(\d)(?!\d))?';

/// The volume or season a chapter is filed under, which is not its number.
final RegExp _aside = RegExp(
  r'(?<!\p{L})(?:volume|vol|tome|том|season|version|ver|s|v)\.?\s*\d+(?:\.\d+)?',
  caseSensitive: false,
  unicode: true,
);

final RegExp _extra = RegExp(
  r'(?<!\p{L})(?:extra|special|omake|bonus|side|spin|prologue|epilogue|'
  r'afterword|notice|announcement)',
  caseSensitive: false,
  unicode: true,
);

final RegExp _tagged = RegExp(
  '(?<!\\p{L})$_chapterWord[\\s.:#№]*$_digits',
  caseSensitive: false,
  unicode: true,
);

final RegExp _leading = RegExp(
  '^[\\s#№第]*$_digits(?=\\s*(?:\$|[-–—:.,|)~話话章]|$_chapterWord))',
  caseSensitive: false,
  unicode: true,
);

final RegExp _trailing = RegExp('^\\D*\\s$_digits\\s*\$', unicode: true);

/// The number a chapter's name gives it, or null when it gives none that can
/// be trusted: "Vol. 3 Extra 2" is not chapter 2.
double? chapterNumberIn(String label) {
  final name = label.replaceAll(_aside, ' ').trim();
  final match =
      _leading.firstMatch(name) ??
      _tagged.firstMatch(name) ??
      _trailing.firstMatch(name);
  if (match == null || _extra.hasMatch(name.substring(0, match.end))) {
    return null;
  }
  final part = match.group(2) ?? match.group(3) ?? '0';
  return double.tryParse('${match.group(1)}.$part');
}

final Expando<(double?,)> _numbers = Expando();

/// The number [chapter] is known by, whoever says it: the source, or its name.
double? chapterNumberOf(EpisodeEntity chapter) => (_numbers[chapter] ??= (
  chapter.sourceNumber ?? chapterNumberIn(chapter.label),
)).$1;

/// "34", and "34.5" for a half chapter.
String chapterNumberText(double number) =>
    number == number.roundToDouble() ? '${number.round()}' : '$number';

final RegExp _season = RegExp(
  r'(?<!\p{L})s(?:eason)?\.?\s*(\d+)',
  caseSensitive: false,
  unicode: true,
);

/// The season and volume a name files its chapter under, or null.
(String?, int?)? _partOf(EpisodeEntity c) {
  final part = (_season.firstMatch(c.label)?.group(1), volumeOf(c.label));
  return part == (null, null) ? null : part;
}

/// The numbers that name more than one of [chapters]: numbering that starts
/// again with every volume, or a chapter in two parts. The same chapter from
/// another translation group is not that.
Set<double> repeatedNumbers(List<EpisodeEntity> chapters) {
  final seen = <(double, String)>{};
  final parts = <double, (String?, int?)>{};
  final repeated = <double>{};
  for (final c in chapters) {
    final number = chapterNumberOf(c);
    if (number == null) continue;
    if (!seen.add((number, c.scanlator ?? ''))) repeated.add(number);
    final part = _partOf(c);
    if (part != null && parts.putIfAbsent(number, () => part) != part) {
      repeated.add(number);
    }
  }
  return repeated;
}

/// The chapters a reader turns through, and where the one at [index] is among
/// them, when a source lists each chapter once per translation group.
///
/// With a [group] chosen, that group's chapters. Without one, each chapter
/// once: from the group of the chapter being opened, or where that group has
/// none, from the one that translated the most.
///
/// `ends` says whether the last of them is the last there is: a group can be
/// behind the others.
({List<EpisodeEntity> chapters, int index, bool ends}) readingRun(
  List<EpisodeEntity> chapters,
  int index, {
  String? group,
}) {
  final whole = (chapters: chapters, index: index, ends: true);
  if (index < 0 || index >= chapters.length) return whole;
  final opened = chapters[index];
  String groupOf(EpisodeEntity c) => c.scanlator ?? '';

  if (group != null && groupOf(opened) == group) {
    final own = [
      for (final c in chapters)
        if (groupOf(c) == group) c,
    ];
    final last = chapterNumberOf(chapters.last);
    final ownLast = chapterNumberOf(own.last);
    return (
      chapters: own,
      index: own.indexOf(opened),
      ends:
          own.last == chapters.last ||
          (last != null && ownLast != null && ownLast >= last),
    );
  }

  final counts = <String, int>{};
  for (final c in chapters) {
    counts[groupOf(c)] = (counts[groupOf(c)] ?? 0) + 1;
  }
  if (counts.length < 2) return whole;

  int rank(EpisodeEntity c) =>
      groupOf(c) == groupOf(opened) ? chapters.length + 1 : counts[groupOf(c)]!;
  final repeated = repeatedNumbers(chapters);
  final best = <Object, EpisodeEntity>{};
  Object? keyOf(EpisodeEntity c) {
    final number = chapterNumberOf(c);
    if (number == null) return null;
    return (number, repeated.contains(number) ? _partOf(c) : null);
  }

  for (final c in chapters) {
    final key = keyOf(c);
    if (key == null) continue;
    final other = best[key];
    if (other == null || rank(c) > rank(other)) best[key] = c;
  }
  final run = [
    for (final c in chapters)
      if (keyOf(c) case final key
          when key == null || groupOf(best[key]!) == groupOf(c))
        c,
  ];
  return (chapters: run, index: run.indexOf(opened), ends: true);
}
