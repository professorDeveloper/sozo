import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/home/domain/entities/home_data_entity.dart';
import 'package:soplay/features/home/domain/usecase/home_usecase.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';

import 'home_event.dart';
import 'home_state.dart';

class HomeBloc extends Bloc<HomeEvent, HomeState> {
  final HomeUseCase useCase;

  /// Which load is the current one.
  ///
  /// Eleven places add [HomeLoad]: the page mounting, the shell seeing its first
  /// provider, the source being changed from anywhere in the app, two
  /// pull-to-refreshes, two Retry buttons and two Cloudflare solves. Bloc's
  /// default transformer runs them concurrently, so two of those overlap
  /// routinely — and the one that EMITS is whichever provider's backend answers
  /// last, not whichever the viewer picked last. Switching source twice in
  /// quick succession landed on the first source's rows, and a Retry that
  /// arrived while a refresh was still out repainted the error it had just
  /// cleared.
  ///
  /// Only one place could ever fix that, which is here where they all meet. The
  /// newest load wins; an older one still runs to completion but is not allowed
  /// to speak. Same pattern, and for the same reason, as SearchBloc's run token.
  int _runToken = 0;

  /// Which source a load is for. Null in tests that do not care, and then
  /// nothing is cached.
  final String Function()? currentProvider;

  /// The last Home each source produced, newest last.
  ///
  /// Switching Watch → Manga → Watch reloaded Watch's Home from the network
  /// behind a skeleton, for rows the app had shown seconds earlier. A source
  /// that has been shown recently now comes back at once and refreshes
  /// underneath.
  final Map<String, ({DateTime at, HomeLoaded home})> _recent = {};
  static const int _recentLimit = 6;
  static const Duration _recentFor = Duration(hours: 2);

  /// The source id alone is not what decides which rows the backend sent.
  ///
  /// Home is answered differently per profile (`X-Sozo-Profile`) and per the
  /// 18+ setting (`X-Sozo-Adult`), so an entry filed under the source id was
  /// handed back across a profile switch: stepping into the Kids profile
  /// painted the previous profile's rows, adult posters included, for as long
  /// as the silent reload took. Keying by what the request actually varied on
  /// keeps each profile's Home to itself, and costs one string.
  static String _recentKey(String provider, String viewer) =>
      '$provider|$viewer';

  static String _viewer() {
    final scope = ProfileScope.namespace ?? '';
    // Asked through the registry rather than injected: this bloc is built in
    // tests with nothing else registered, and a cache key is not worth a new
    // constructor argument on every call site. Unregistered reads as "not
    // adult", which is the safe way round.
    if (!getIt.isRegistered<HiveService>()) return '$scope|0';
    final hive = getIt<HiveService>();
    return '$scope|${hive.showAdultContent ? 1 : 0}|${hive.getUser()?.id}';
  }

  /// Whose Home is on screen, and of which source.
  String? _shownKey;
  String? _shownTo;

  HomeBloc({required this.useCase, this.currentProvider})
    : super(HomeInitial()) {
    on<HomeLoad>(_onHomeLoad);
  }

  /// The catalogue load already asking a source, joined rather than repeated.
  ///
  /// A mode switch, a source pick and a rail change can each ask for Home in
  /// the same moment; they used to become three identical requests — and for
  /// an extension source, three calls queued one behind another in its
  /// runtime, so the Home the viewer waited for took three times as long.
  Future<Result<HomeDataEntity>>? _inflight;
  String? _inflightFor;

  Future<Result<HomeDataEntity>> _catalogueFor(String provider, String key) {
    final running = _inflight;
    if (running != null && provider.isNotEmpty && _inflightFor == key) {
      return running;
    }
    final call = useCase();
    _inflight = call;
    _inflightFor = key;
    call.whenComplete(() {
      if (identical(_inflight, call)) {
        _inflight = null;
        _inflightFor = null;
      }
    });
    return call;
  }

  /// How long another source's rows stay up under the new source's name. A
  /// source behind a slow check kept them there for half a minute.
  static const Duration otherRowsFor = Duration(milliseconds: 1500);

  /// How long the rows wait for the genres, so that both come in together.
  static const Duration genresFor = Duration(milliseconds: 600);

  /// What [call] says within [wait], or null.
  static Future<T?> _within<T extends Object>(Future<T> call, Duration wait) {
    final said = Completer<T?>();
    final timer = Timer(wait, () {
      if (!said.isCompleted) said.complete(null);
    });
    call.then(
      (value) {
        timer.cancel();
        if (!said.isCompleted) said.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        timer.cancel();
        if (!said.isCompleted) said.completeError(error, stack);
      },
    );
    return said.future;
  }

  void _remember(String key, HomeLoaded home) {
    _recent.remove(key);
    _recent[key] = (at: DateTime.now(), home: home);
    if (_recent.length > _recentLimit) _recent.remove(_recent.keys.first);
  }

  Future<void> _onHomeLoad(HomeLoad event, Emitter<HomeState> emit) async {
    final token = ++_runToken;
    final provider = currentProvider?.call() ?? '';
    final viewer = _viewer();
    final recentKey = _recentKey(provider, viewer);
    final recent = provider.isEmpty ? null : _recent[recentKey];
    final before = state;
    var showedRecent = false;
    if (recent != null &&
        DateTime.now().difference(recent.at) < _recentFor &&
        !(before is HomeLoaded &&
            identical(before.homeData, recent.home.homeData))) {
      emit(recent.home);
      _shownKey = recentKey;
      _shownTo = viewer;
      showedRecent = true;
    } else if (!event.silent || before is! HomeLoaded || _shownTo != viewer) {
      // Another source's rows may stay up while this one loads. Another
      // profile's may not.
      emit(HomeLoading());
    }

    // Catalog first, genres only if it arrived.
    //
    // The order used to be the other way round, which meant a provider whose
    // catalog is down still paid for a genres round-trip on every load — and
    // the genres endpoint answers from a static list, so it cheerfully returned
    // 18 of them for a source that could not produce a single title. Nothing
    // rendered them, because a failed catalog emits [HomeError], but the app was
    // still asking a question whose answer it had already decided to throw away.
    final catalogue = _catalogueFor(provider, recentKey);
    if (state is HomeLoaded && _shownKey != recentKey) {
      final soon = await _within(catalogue, otherRowsFor);
      if (token != _runToken) return;
      if (soon == null) emit(HomeLoading());
    }
    final result = await catalogue;
    if (token != _runToken) return;
    debugPrint(
      '[HomeBloc] home: ${result.isSuccess ? 'ok' : 'fail: ${result.getErrorOrNull()}'}',
    );
    switch (result) {
      case Success(:final value):
        debugPrint(
          '[HomeBloc] banner=${value.banner.length} sections=${value.sections.length}',
        );
        // The rows do not wait for the genres: a server that took 25 seconds
        // to fail at them kept a Home that had long arrived off the screen.
        final asked = useCase.callGenres();
        final soon = await _within(asked, genresFor);
        // Checked again: the genres round-trip is a second window for a newer
        // load to have started, and this one is about to emit the rows that go
        // with the provider that was current when it began.
        if (token != _runToken) return;
        final known = provider.isEmpty ? null : _recent[recentKey]?.home.genres;
        void show(List<GenreEntity> genres) {
          final loaded = HomeLoaded(genres, value);
          if (provider.isNotEmpty) _remember(recentKey, loaded);
          emit(loaded);
          _shownKey = recentKey;
          _shownTo = viewer;
        }

        show(soon?.getOrNull() ?? known ?? const []);
        if (soon != null) return;
        final late = (await asked).getOrNull();
        if (token != _runToken || late == null) return;
        show(late);
      case Failure(:final error):
        // The rows just restored stay: a refresh that failed is not a reason
        // to replace a Home that was working a moment ago with an error.
        final kept = state;
        if (event.silent && kept is HomeLoaded && _shownKey == recentKey) {
          emit(HomeRefreshFailed(kept));
          return;
        }
        if (showedRecent) return;
        emit(HomeError(error.toString()));
    }
  }
}
