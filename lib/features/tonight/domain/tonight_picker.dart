import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';

/// Titles to leave out, known by address and by name: the same film is saved
/// from one source and suggested by another.
class TonightTitles {
  TonightTitles({
    Iterable<String> urls = const [],
    Iterable<String> titles = const [],
    this.at,
  }) : urls = urls.toSet(),
       names = {for (final title in titles) tonightName(title)}..remove('');

  final Set<String> urls;
  final Set<String> names;

  /// Asked too, for a list that knows more addresses than it lists.
  final bool Function(String url)? at;

  bool has(TonightCandidate title) =>
      title.names.any(names.contains) ||
      title.urls.any((url) => urls.contains(url) || (at?.call(url) ?? false));
}

/// Puts what could be watched tonight in the order it is suggested.
class TonightPicker {
  TonightPicker({
    required this.now,
    required this.seed,
    this.mood,
    this.kind,
    TonightTitles? watched,
    TonightTitles? dropped,
    TonightTitles? private,
    this.passed = const {},
    this.hideAdult = true,
    this.kids = false,
    this.offline = false,
    this.unsureOfMood = false,
    this.plays,
  }) : watched = watched ?? TonightTitles(),
       dropped = dropped ?? TonightTitles(),
       private = private ?? TonightTitles();

  final DateTime now;

  /// The same all evening, another one the next.
  final int seed;

  final TonightMood? mood;
  final TonightKind? kind;
  final TonightTitles watched;
  final TonightTitles dropped;
  final TonightTitles private;

  /// When each title was said no to, by [TonightCandidate.key].
  final Map<String, DateTime> passed;
  final bool hideAdult;
  final bool kids;
  final bool offline;

  /// Whether the person's own titles whose genre nobody knows may follow the
  /// ones that fit the mood.
  final bool unsureOfMood;

  /// Whether a source answers.
  final bool Function(String provider)? plays;

  /// How long a title said no to rests.
  static const Duration rest = Duration(days: 5);

  /// Continue Watching already has what was on yesterday.
  static const Duration fresh = Duration(days: 2);

  /// How many of the person's own titles come before the source's join in.
  static const int ownFirst = 6;

  List<TonightCandidate> pick(Iterable<TonightCandidate> from) {
    final all = from.toList();
    final never = _never(all);
    final titles = _merged([
      for (final title in all)
        if (_allowed(title) && !never.has(title) && !_rests(title)) title,
    ]);

    final tiers = <int, List<TonightCandidate>>{};
    for (final title in titles) {
      final tier = _tier(title);
      if (tier != null) (tiers[tier] ??= []).add(title);
    }
    return [
      for (final tier in tiers.keys.toList()..sort()) ..._mixed(tiers[tier]!),
    ];
  }

  /// Whether a title already on screen may stay there.
  bool keeps(TonightCandidate title) =>
      _allowed(title) &&
      !watched.has(title) &&
      !dropped.has(title) &&
      !private.has(title);

  bool _allowed(TonightCandidate title) {
    if (title.movie.url.isEmpty || title.names.isEmpty) return false;
    if (hideAdult && (title.adult || isAdultGenre(title.genres ?? const {}))) {
      return false;
    }
    if (!title.onDevice && !(plays?.call(title.movie.provider) ?? true)) {
      return false;
    }
    final reason = title.reason;
    if (reason is LikeReason &&
        private.names.contains(tonightName(reason.title))) {
      return false;
    }
    if (!kids) return true;
    // Downloads and what a grown-up finished belong to the whole device.
    return switch (reason) {
      StoppedReason() || SavedReason() || WatchLaterReason() => true,
      LikeReason() || OnDeviceReason() => false,
      GenreReason() || RailReason() => isKidsGenre(title.genres ?? const {}),
    };
  }

  /// A title kept out under one name takes its other names and addresses with
  /// it, so a second source cannot bring it back.
  TonightTitles _never(List<TonightCandidate> all) {
    final out = [
      for (final title in all)
        if (watched.has(title) || dropped.has(title) || private.has(title))
          title,
    ];
    return TonightTitles(
      urls: [for (final title in out) ...title.urls],
      titles: [
        for (final title in out) ...[
          title.movie.title,
          ...title.movie.altTitles,
        ],
      ],
    );
  }

  bool _rests(TonightCandidate title) {
    if (passed.isEmpty) return false;
    for (final key in title.names.followedBy(title.urls)) {
      final at = passed[key];
      // abs: a clock set back must not keep a title away for a year.
      if (at != null && now.difference(at).abs() < rest) return true;
    }
    return false;
  }

  /// One entry a title. The person's own reason wins over the source's.
  List<TonightCandidate> _merged(List<TonightCandidate> titles) {
    final ranked = [
      for (var rank = 0; rank <= _lastRank; rank++)
        ...titles.where((title) => _rank(title.reason) == rank),
    ];
    final out = <TonightCandidate>[];
    final places = <String, int>{};
    for (final title in ranked) {
      final keys = {...title.urls, ...title.names};
      final at = keys.map((key) => places[key]).nonNulls.firstOrNull;
      if (at == null) {
        out.add(title);
      } else {
        out[at] = out[at].filledFrom(title);
      }
      for (final key in keys) {
        places.putIfAbsent(key, () => at ?? out.length - 1);
      }
    }
    return out;
  }

  static const int _lastRank = 5;

  static int _rank(TonightReason reason) => switch (reason) {
    StoppedReason() => 0,
    SavedReason() => 1,
    WatchLaterReason() => 2,
    LikeReason() => 3,
    OnDeviceReason() => 4,
    GenreReason() || RailReason() => _lastRank,
  };

  /// What fits comes before what might. Null: does not fit.
  int? _tier(TonightCandidate title) {
    var tier = offline && !title.onDevice ? 1 : 0;
    if (kind != null) {
      if (title.kind != null && title.kind != kind) return null;
      if (title.kind == null) tier += 2;
    }
    final mood = this.mood;
    if (mood != null && !mood.matches(title.genres ?? const {})) {
      if (!unsureOfMood || title.genres != null || !title.reason.isOwn) {
        return null;
      }
      tier += 4;
    }
    return tier;
  }

  List<TonightCandidate> _mixed(List<TonightCandidate> titles) {
    final own = _own(titles.where((t) => t.reason.isOwn));
    final source = _source(titles.where((t) => !t.reason.isOwn));
    final out = own.take(ownFirst).toList();
    var o = out.length;
    var s = 0;
    while (o < own.length || s < source.length) {
      if (s < source.length) out.add(source[s++]);
      if (o < own.length) out.add(own[o++]);
    }
    return out;
  }

  /// A saved one, one left in the middle, one like the finished, one on the
  /// device, and round again.
  List<TonightCandidate> _own(Iterable<TonightCandidate> titles) {
    final saved = <TonightCandidate>[];
    final stopped = <TonightCandidate>[];
    final justOn = <TonightCandidate>[];
    final like = <TonightCandidate>[];
    final device = <TonightCandidate>[];
    for (final title in titles) {
      switch (title.reason) {
        case StoppedReason(:final entry):
          final at = DateTime.fromMillisecondsSinceEpoch(entry.item.watchedAt);
          (now.difference(at) < fresh ? justOn : stopped).add(title);
        case LikeReason():
          like.add(title);
        case OnDeviceReason():
          device.add(title);
        default:
          saved.add(title);
      }
    }
    _shuffle(saved);
    _shuffle(device);
    _byWorth(like);
    final groups = [saved, stopped, like, device];
    final longest = groups.fold(0, (n, g) => g.length > n ? g.length : n);
    return [
      for (var i = 0; i < longest; i++)
        for (final group in groups)
          if (i < group.length) group[i],
      ...justOn,
    ];
  }

  /// Better rated first, never two of one row or genre in a line while there
  /// is another within reach.
  List<TonightCandidate> _source(Iterable<TonightCandidate> titles) {
    final left = titles.toList();
    _byWorth(left);
    final out = <TonightCandidate>[];
    String? last;
    while (left.isNotEmpty) {
      var at = left.take(_reach).toList().indexWhere((t) => _shelf(t) != last);
      if (at < 0) at = 0;
      final title = left.removeAt(at);
      last = _shelf(title);
      out.add(title);
    }
    return out;
  }

  static const int _reach = 8;

  static String? _shelf(TonightCandidate title) => switch (title.reason) {
    GenreReason(:final genre) => genre,
    RailReason(:final rail) => rail,
    _ => null,
  };

  void _shuffle(List<TonightCandidate> titles) => _sortBy(titles, (_) => 0);

  void _byWorth(List<TonightCandidate> titles) => _sortBy(titles, (title) {
    final rating = title.movie.rating ?? 0;
    return rating > 0 ? rating : 6;
  });

  void _sortBy(
    List<TonightCandidate> titles,
    double Function(TonightCandidate title) worth,
  ) {
    final score = {
      for (final title in titles) title: worth(title) + _roll(title.key) * 1.5,
    };
    titles.sort((a, b) => score[b]!.compareTo(score[a]!));
  }

  /// 0 to 1, the same for one title all evening. Not `String.hashCode`, which
  /// is free to change between runs.
  double _roll(String key) {
    const mask = 0xffffffff;
    var h = (0x811c9dc5 ^ (seed * 0x9e3779b1)) & mask;
    for (final unit in key.codeUnits) {
      h = ((h ^ unit) * 0x01000193) & mask;
    }
    h = ((h ^ (h >> 15)) * 0x2c1b3c6d) & mask;
    h ^= h >> 12;
    return h / mask;
  }
}

/// A number for the evening [now] belongs to, which lasts until six.
int tonightSeed(DateTime now) {
  final evening = now.subtract(const Duration(hours: 6));
  return DateTime.utc(
    evening.year,
    evening.month,
    evening.day,
  ).difference(DateTime.utc(2020)).inDays;
}
