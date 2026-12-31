import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/data/tonight_store.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';
import 'package:soplay/features/tonight/domain/tonight_picker.dart';
import 'package:soplay/features/tonight/presentation/bloc/tonight_state.dart';

class TonightCubit extends Cubit<TonightState> {
  TonightCubit(this.pool) : super(const TonightState()) {
    pool.changes.addListener(_onChanges);
  }

  final TonightPool pool;

  HomeDataEntity? _home;
  List<GenreEntity> _genres = const [];
  List<TonightCandidate> _like = const [];
  final Map<String, List<TonightCandidate>> _pages = {};
  final Set<String> _looked = {};

  bool _started = false;
  bool _homeFailed = false;
  bool _away = false;
  bool _stale = false;
  bool _moved = false;
  int _asked = 0;
  DateTime _dealtAt = DateTime(0);
  Timer? _changed;
  Timer? _settled;

  static const int _genresAtOnce = 3;

  /// A title that does not fit the mood gives way to one that does only this
  /// soon after it appeared: later a finger may be on its way to Watch.
  static const Duration _mayYield = Duration(seconds: 4);

  /// Shows the first title from what is on the device, then asks the source.
  void start({
    HomeDataEntity? home,
    List<GenreEntity> genres = const [],
    bool homeFailed = false,
  }) {
    _started = true;
    _homeFailed = homeFailed;
    _take(home, genres);
    unawaited(pool.forgetPrivate());
    _begin();
  }

  void _take(HomeDataEntity? home, List<GenreEntity> genres) {
    _home = home;
    _genres = [
      for (final genre in genres)
        if (!isAdultGenre([genre.slug, genre.label])) genre,
    ];
  }

  void _begin() {
    _deal(asking: true);
    unawaited(_ask());
  }

  /// Home finished loading after the page opened.
  void homeLoaded(HomeDataEntity home, List<GenreEntity> genres) {
    if (!_started || identical(home, _home)) return;
    final first = _home == null;
    _homeFailed = false;
    _take(home, genres);
    first && !_moved ? _begin() : _refill();
  }

  void homeFailed() {
    _homeFailed = true;
    if (_started && !state.asking) emit(state.copyWith(failed: true));
  }

  void setMood(TonightMood? mood) {
    if (mood == state.mood) return;
    unawaited(pool.store.setMood(mood));
    _begin();
  }

  void setKind(TonightKind? kind) {
    if (kind == state.kind) return;
    unawaited(pool.store.setKind(kind));
    _deal();
  }

  void anyMood() {
    unawaited(pool.store.setMood(null));
    unawaited(pool.store.setKind(null));
    _begin();
  }

  void startOver() {
    unawaited(pool.store.forgetTonight());
    _begin();
  }

  /// On to the title at [index]. The ones left behind are said no to; one gone
  /// back to is not any more.
  void goTo(int index) {
    final from = state.index;
    final to = index.clamp(0, state.cards.length);
    if (to == from) return;
    _moved = true;
    for (var i = from; i < to; i++) {
      unawaited(pool.store.pass(state.cards[i].key));
    }
    if (to < from) {
      final back = {for (var i = to; i < from; i++) state.cards[i].key};
      unawaited(pool.store.forget((key, _) => back.contains(key)));
    }
    emit(state.copyWith(index: to, canStartOver: to > 0 || state.canStartOver));
    _learnSoon();
  }

  /// The title page or the player is over this one: history changes every few
  /// seconds there, and nobody is looking here.
  void away() => _away = true;

  void back() {
    _away = false;
    if (_stale) _refill();
    if (state.offline) unawaited(_ask());
  }

  void _onChanges() {
    if (!_started) return;
    _stale = true;
    if (_away) return;
    _changed?.cancel();
    _changed = Timer(const Duration(milliseconds: 300), _refill);
  }

  TonightMood? get _mood {
    final mood = pool.store.mood;
    return mood != null && _moods.contains(mood) ? mood : null;
  }

  /// Not a question for a child: everything they are shown is for children.
  List<TonightMood> get _moods => ProfileScope.isKids
      ? const []
      : TonightMood.among([
          for (final genre in _genres) ...[genre.slug, genre.label],
        ]);

  List<TonightCandidate> _everything() => [
    ...pool.own(),
    ..._like,
    for (final page in _pages.values) ...page,
    if (_home case final home?) ...pool.rails(home),
  ];

  TonightPicker _picker({
    required TonightMood? mood,
    required TonightKind? kind,
    required bool asking,
  }) => pool.picker(
    mood: mood,
    kind: kind,
    offline: state.offline,
    // Until the genre pages are here, or when they are not coming, the
    // person's own titles are better than nothing. The page says which.
    unsureOfMood: asking || state.failed || state.offline,
  );

  TonightPicker get _pickerNow =>
      _picker(mood: state.mood, kind: state.kind, asking: state.asking);

  void _deal({bool? asking}) {
    asking ??= state.asking;
    _stale = false;
    _moved = false;
    _dealtAt = pool.now();
    final all = _everything();
    final mood = _mood;
    final kind = pool.store.kind;
    final evening = pool.now().subtract(TonightStore.evening);
    emit(
      TonightState(
        cards: _picker(mood: mood, kind: kind, asking: asking).pick(all),
        deck: state.deck + 1,
        moods: _moods,
        mood: mood,
        kind: kind,
        showsKinds: _tellsKinds(all) || kind != null,
        asking: asking,
        offline: state.offline,
        failed: state.failed,
        canStartOver: pool.store.passed.values.any(evening.isBefore),
        sourceName: pool.sourceName,
      ),
    );
    _learnSoon();
  }

  /// New titles join behind the ones already seen, the one on screen and the
  /// one ready after it.
  void _refill() {
    _changed?.cancel();
    _stale = false;
    final picker = _pickerNow;
    final all = _everything();
    final kept = <TonightCandidate>[];
    var index = state.index;
    for (final (i, title) in state.cards.take(state.index + 2).indexed) {
      final stays =
          picker.keeps(title) && (i <= state.index || _fits(title, state.mood));
      if (stays) {
        kept.add(title);
      } else if (i < state.index) {
        index--;
      }
    }
    final known = {
      for (final title in kept) ...title.names,
      for (final title in kept) ...title.urls,
    };
    final cards = [
      ...kept,
      for (final title in picker.pick(all))
        if (!title.names.any(known.contains) && !title.urls.any(known.contains))
          title,
    ];
    emit(
      state.copyWith(
        cards: cards,
        index: math.min(index, cards.length),
        moods: _moods,
        showsKinds: _tellsKinds(all) || state.kind != null,
      ),
    );
    _learnSoon();
  }

  static bool _tellsKinds(List<TonightCandidate> titles) =>
      TonightKind.values.every((kind) => titles.any((t) => t.kind == kind));

  static bool _fits(TonightCandidate title, TonightMood? mood) =>
      mood == null || mood.matches(title.genres ?? const {});

  Future<void> _ask() async {
    final asked = ++_asked;
    bool stale() => isClosed || asked != _asked;

    if (!state.asking || state.failed) {
      emit(state.copyWith(asking: true, failed: false));
    }
    final offline = await pool.hasNoNetwork();
    if (stale()) return;
    if (offline) {
      emit(state.copyWith(asking: false, offline: true));
      _moved ? _refill() : _deal();
      return;
    }
    if (state.offline) emit(state.copyWith(offline: false));

    var answered = false;
    var wanted = 0;
    Future<void> page(
      GenreEntity genre,
      int number, {
      bool extra = false,
    }) async {
      final id = '${genre.slug}#$number';
      if (!extra) wanted++;
      final titles = _pages[id] ?? await pool.genrePage(genre, page: number);
      if (titles == null) return;
      answered = true;
      _pages[id] = titles;
      if (!stale()) _join();
    }

    final genres = _genresToAsk();
    final evening = tonightSeed(pool.now());
    await Future.wait([
      for (final genre in genres) page(genre, 1),
      // Beyond the first page, or the same few would lead every evening.
      if (genres.isNotEmpty) page(genres.first, 2 + evening % 3, extra: true),
      if (_like.isEmpty)
        () async {
          _like = await pool.likeFinished();
          if (_like.isNotEmpty && !stale()) _join();
        }(),
    ]);
    if (stale()) return;
    emit(
      state.copyWith(
        asking: false,
        failed: wanted > 0 ? !answered : _homeFailed,
      ),
    );
    _join();
  }

  List<GenreEntity> _genresToAsk() {
    final mood = state.mood;
    final fitting = [
      for (final genre in _genres)
        if (mood != null
            ? mood.matches([genre.slug, genre.label])
            : !ProfileScope.isKids || isKidsGenre([genre.slug, genre.label]))
          genre,
    ];
    if (mood != null || fitting.length <= _genresAtOnce) {
      return fitting.take(_genresAtOnce).toList();
    }
    final from = tonightSeed(pool.now()) * _genresAtOnce;
    return [
      for (var i = 0; i < _genresAtOnce; i++)
        fitting[(from + i) % fitting.length],
    ];
  }

  /// Titles from the source are here.
  void _join() {
    final title = state.current;
    final yields =
        !_moved &&
        state.index == 0 &&
        title != null &&
        !_fits(title, state.mood) &&
        pool.now().difference(_dealtAt) < _mayYield;
    if (yields) {
      final dealtAt = _dealtAt;
      _deal();
      _dealtAt = dealtAt;
    } else {
      _refill();
    }
  }

  /// A saved title is a name and a poster. Its own page has the rest, and the
  /// title page needs the same answer if Watch is pressed.
  void _learnSoon() {
    _settled?.cancel();
    if (state.offline) return;
    _settled = Timer(const Duration(milliseconds: 350), () async {
      for (final title in state.cards.skip(state.index).take(2).toList()) {
        if (_isComplete(title) || !_looked.add(title.movie.url)) continue;
        final known = await pool.learn(title);
        if (isClosed) return;
        if (known == null) continue;
        _replace(known);
      }
    });
  }

  static bool _isComplete(TonightCandidate title) =>
      title.movie.year != null && title.movie.rating != null;

  void _replace(TonightCandidate known) {
    final at = state.cards.indexWhere((c) => c.movie.url == known.movie.url);
    if (at < 0) return;
    if (!_pickerNow.keeps(known)) {
      _refill();
      return;
    }
    emit(state.copyWith(cards: [...state.cards]..[at] = known));
  }

  @override
  Future<void> close() {
    _changed?.cancel();
    _settled?.cancel();
    pool.changes.removeListener(_onChanges);
    return super.close();
  }
}
