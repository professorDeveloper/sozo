import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';
import 'package:soplay/features/manga/domain/reading/chapter_number.dart';

/// Which chapters of a reading title have been read, kept by the number a
/// chapter goes by and not by its place in the list, which moves whenever the
/// source files an extra among the old ones.
///
/// Callers still speak in [EpisodeEntity.episode], the place in the list they
/// hold. A title last marked by place is rewritten the first time its list is
/// at hand.
class ReadChapters {
  ReadChapters({ChapterReadStore? store})
    : _store = store ?? ChapterReadStore();

  final ChapterReadStore _store;

  /// The places in [chapters] that have been read.
  Set<int> among(
    String provider,
    String contentUrl,
    List<EpisodeEntity> chapters,
  ) {
    final marks = _store.marks(provider, contentUrl);
    if (marks.isEmpty || chapters.isEmpty) return <int>{};
    final list = _ChapterList(chapters);
    final names = list.named(marks);
    final read = list.read(names);
    _save(provider, contentUrl, marks, names, read);
    return read;
  }

  Future<void> mark(
    String provider,
    String contentUrl,
    List<EpisodeEntity> chapters,
    Iterable<int> episodes,
  ) => _edit(provider, contentUrl, chapters, (list, names) {
    for (final e in episodes) {
      final chapter = list.at(e);
      if (chapter != null && e > 0) names.add(list.nameOf(chapter));
    }
  });

  Future<void> unmark(
    String provider,
    String contentUrl,
    List<EpisodeEntity> chapters,
    Iterable<int> episodes,
  ) => _edit(provider, contentUrl, chapters, (list, names) {
    for (final e in episodes) {
      final chapter = list.at(e);
      if (chapter != null) names.removeWhere((n) => list.names(n, chapter));
    }
  });

  /// Whether a chapter known only by its [label] and the place it once had,
  /// such as a download, has been read.
  bool isRead(
    String provider,
    String contentUrl, {
    required String label,
    required int episode,
  }) {
    final marks = _store.marks(provider, contentUrl);
    if (marks.names.isEmpty) return marks.places.contains(episode);
    final number = chapterNumberIn(label);
    return marks.names.contains('=${label.trim()}') ||
        (number != null && marks.names.contains(chapterNumberText(number)));
  }

  Future<void> _edit(
    String provider,
    String contentUrl,
    List<EpisodeEntity> chapters,
    void Function(_ChapterList list, Set<String> names) edit,
  ) {
    final marks = _store.marks(provider, contentUrl);
    final list = _ChapterList(chapters);
    final names = list.named(marks);
    edit(list, names);
    return _save(provider, contentUrl, marks, names, list.read(names));
  }

  Future<void> _save(
    String provider,
    String contentUrl,
    ReadMarks before,
    Set<String> names,
    Set<int> places,
  ) async {
    if (_same(before.names, names) && _same(before.places, places)) return;
    await _store.write(provider, contentUrl, (names: names, places: places));
  }

  static bool _same(Set<Object> a, Set<Object> b) =>
      a.length == b.length && a.containsAll(b);
}

class _ChapterList {
  _ChapterList(this.chapters)
    : _byPlace = {for (final c in chapters) c.episode: c},
      _repeated = repeatedNumbers(chapters);

  final List<EpisodeEntity> chapters;
  final Map<int, EpisodeEntity> _byPlace;
  final Set<double> _repeated;

  EpisodeEntity? at(int episode) => _byPlace[episode];

  /// "34" for chapter 34. "=Vol. 2 Ch. 1" where the number alone does not tell
  /// the chapter from another, or there is none. "#7" for one with only a
  /// place.
  String nameOf(EpisodeEntity c) {
    final number = _own(c);
    if (number != null) return chapterNumberText(number);
    final label = c.label.trim();
    return label.isEmpty ? '#${c.episode}' : '=$label';
  }

  /// The number that is [c]'s alone in this list.
  double? _own(EpisodeEntity c) {
    final number = chapterNumberOf(c);
    return _repeated.contains(number) ? null : number;
  }

  /// [marks] by name, with every place this list can put a name to resolved.
  Set<String> named(ReadMarks marks) => {
    for (final n
        in marks.names.isEmpty ? marks.places.map((p) => '#$p') : marks.names)
      if (n.startsWith('#')) _resolved(n) else n,
  };

  String _resolved(String place) {
    final chapter = _byPlace[int.tryParse(place.substring(1))];
    return chapter == null ? place : nameOf(chapter);
  }

  /// Whether [name] stands for [c], also when the list it was written from had
  /// more, or fewer, chapters of that number.
  bool names(String name, EpisodeEntity c) {
    if (name == nameOf(c)) return true;
    final number = chapterNumberOf(c);
    if (number == null) return false;
    if (name == chapterNumberText(number)) return true;
    if (!name.startsWith('=')) return false;
    return name == '=${c.label.trim()}' ||
        (!_repeated.contains(number) &&
            chapterNumberIn(name.substring(1)) == number);
  }

  Set<int> read(Set<String> names) {
    final labelled = {
      for (final n in names)
        if (n.startsWith('=')) ?chapterNumberIn(n.substring(1)),
    };
    bool isRead(EpisodeEntity c) {
      final number = chapterNumberOf(c);
      return names.contains(nameOf(c)) ||
          names.contains('=${c.label.trim()}') ||
          (number != null && names.contains(chapterNumberText(number))) ||
          labelled.contains(_own(c));
    }

    return {
      for (final c in chapters)
        if (isRead(c)) c.episode,
    };
  }
}
