import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';

/// What is kept of one title: the names of its read chapters, and their places
/// in the list as it last was. A title marked before names were kept, and every
/// title that is watched rather than read, has places only.
typedef ReadMarks = ({Set<String> names, Set<int> places});

extension ReadMarksX on ReadMarks {
  bool get isEmpty => names.isEmpty && places.isEmpty;
}

/// Which chapters of a title have been read.
///
/// The app knew whether a chapter had been REPORTED to a tracker this session
/// (`ChapterProgress`) and where the reader had got to in the one chapter it
/// was last in (history), and neither survives as "I have read this". So a
/// chapter list of four hundred rows looked identical whether you had read one
/// of them or three hundred — the single most useful thing a reader can be told
/// about a list, and it was not there.
///
/// Append-only except for an explicit unmark. Reading on past a chapter, going
/// back to re-read it, closing and reopening it, switching source, and the
/// tracker ledger being cleared at the end of a session all leave the mark
/// exactly where it was: the only two things that remove one are the reader
/// asking to, and the title's whole record being cleared.
///
/// A chapter is kept by name, see ReadChapters. This is only where the names
/// are written down.
///
/// Episodes ticked as watched live here too, under their own source — see
/// WatchedEpisodes for what else ticking one does.
///
/// Every operation is best-effort. The reader has to keep working when the box
/// is unavailable, which is every widget test and the moment before Hive opens.
class ChapterReadStore {
  ChapterReadStore();

  static const String _prefix = 'chapters_read:';

  Box<dynamic>? get _box {
    try {
      return Hive.box(ProfileScope.box(AppConstants.historyBox));
    } catch (_) {
      return null;
    }
  }

  /// One title, identified by the source it is read on and its url there.
  ///
  /// Both halves matter: the same work on two sources is two chapter lists that
  /// rarely agree on numbering, and merging them would mark chapters read that
  /// nobody opened.
  static String keyFor(String provider, String contentUrl) =>
      '$_prefix$provider|$contentUrl';

  /// The chapter numbers marked read, or an empty set.
  Set<int> read(String provider, String contentUrl) =>
      marks(provider, contentUrl).places;

  ReadMarks marks(String provider, String contentUrl) {
    final names = <String>{};
    final places = <int>{};
    final raw = _box?.get(keyFor(provider, contentUrl));
    if (raw is List) {
      for (final v in raw) {
        if (v is String) names.add(v);
        if (v is num) places.add(v.toInt());
      }
    }
    return (names: names, places: places);
  }

  Future<void> write(
    String provider,
    String contentUrl,
    ReadMarks marks,
  ) async {
    final box = _box;
    if (box == null) return;
    final key = keyFor(provider, contentUrl);
    try {
      if (marks.isEmpty) {
        await box.delete(key);
      } else {
        await box.put(key, [...marks.names, ...marks.places.toList()..sort()]);
      }
    } catch (e) {
      debugPrint('[chapters] could not write read state: $e');
    }
  }

  /// Carries the marks of one title over to another, with [places] giving the
  /// new place of each old one.
  Future<void> move({
    required String fromProvider,
    required String from,
    required String provider,
    required String to,
    required Map<int, int> places,
  }) async {
    final old = marks(fromProvider, from);
    if (old.isEmpty) return;
    final there = marks(provider, to);
    final moved = {for (final p in old.places) places[p] ?? p};
    final named = old.names.isNotEmpty || there.names.isNotEmpty;
    await write(provider, to, (
      names: {
        ...there.names,
        for (final n in old.names)
          if (int.tryParse(n.replaceFirst('#', '')) case final p?
              when n.startsWith('#'))
            '#${places[p] ?? p}'
          else
            n,
        if (named && there.names.isEmpty)
          for (final p in there.places) '#$p',
        if (named && old.names.isEmpty)
          for (final p in moved) '#$p',
      },
      places: {...there.places, ...moved},
    ));
    await clear(fromProvider, from);
  }

  bool isRead(String provider, String contentUrl, int chapter) =>
      read(provider, contentUrl).contains(chapter);

  /// Marks [chapters] read. Numbers at or below zero are ignored.
  ///
  /// A source numbers extras, omakes and announcements 0 or less, and a mark on
  /// one of those is a mark the reader cannot see or undo — the same rule the
  /// tracker ledger applies, for the same reason.
  Future<void> mark(
    String provider,
    String contentUrl,
    Iterable<int> chapters,
  ) => _write(provider, contentUrl, (current) {
    var changed = false;
    for (final c in chapters) {
      if (c > 0 && current.add(c)) changed = true;
    }
    return changed;
  });

  Future<void> unmark(
    String provider,
    String contentUrl,
    Iterable<int> chapters,
  ) => _write(provider, contentUrl, (current) {
    var changed = false;
    for (final c in chapters) {
      if (current.remove(c)) changed = true;
    }
    return changed;
  });

  /// Forgets everything known about one title.
  Future<void> clear(String provider, String contentUrl) async {
    try {
      await _box?.delete(keyFor(provider, contentUrl));
    } catch (_) {}
  }

  /// Applies [edit] to the stored set and writes it back only if it said
  /// something changed.
  ///
  /// The guard is not an optimisation. The reader marks the current chapter on
  /// every position update once it is past the threshold, which is several
  /// times a second on a scroll — writing an identical list each time would put
  /// a Hive flush on the scroll path for no change at all.
  Future<void> _write(
    String provider,
    String contentUrl,
    bool Function(Set<int> current) edit,
  ) async {
    final kept = marks(provider, contentUrl);
    if (edit(kept.places)) await write(provider, contentUrl, kept);
  }
}
