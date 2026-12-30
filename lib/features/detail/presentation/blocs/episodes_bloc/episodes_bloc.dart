import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';

part 'episodes_event.dart';
part 'episodes_state.dart';

class EpisodesBloc extends Bloc<EpisodesEvent, EpisodesState> {
  final GetEpisodesUseCase useCase;
  final OfflineTitleRepository? offline;
  final Future<bool> Function()? isOffline;

  EpisodesBloc({required this.useCase, this.offline, this.isOffline})
    : super(const EpisodesInitial()) {
    on<EpisodesLoad>(_onLoad);
    on<EpisodesPrepare>(_onPrepare);
    on<EpisodesReset>((_, emit) {
      _run++;
      emit(const EpisodesInitial());
    });
  }

  int _run = 0;

  /// How long a list still answers a tap: what it names can move.
  static const Duration keepAhead = Duration(minutes: 3);

  _Ahead? _ahead;

  _Ahead? _aheadFor(String contentUrl, String? provider) {
    final ahead = _ahead;
    if (ahead == null ||
        ahead.contentUrl != contentUrl ||
        ahead.provider != provider) {
      return null;
    }
    final at = ahead.answeredAt;
    return at == null || DateTime.now().difference(at) < keepAhead
        ? ahead
        : null;
  }

  _Ahead _ask(String contentUrl, String? provider, {bool fresh = false}) {
    final ahead = _ahead = _Ahead(
      contentUrl,
      provider,
      useCase(contentUrl, provider: provider, fresh: fresh),
    );
    unawaited(
      ahead.answer.then((result) {
        if (result is Success<PlaybackEntity>) {
          ahead.answeredAt = DateTime.now();
        } else if (identical(_ahead, ahead)) {
          _ahead = null;
        }
      }),
    );
    return ahead;
  }

  Future<void> _onPrepare(
    EpisodesPrepare event,
    Emitter<EpisodesState> emit,
  ) async {
    final EpisodesPrepare(:contentUrl, :provider, :again, :fresh) = event;
    final ahead =
        (again ? null : _aheadFor(contentUrl, provider)) ??
        _ask(contentUrl, provider, fresh: fresh);
    final result = await ahead.answer;
    // Asked again since, or a tap is being answered with it.
    if (_ahead != null && !identical(_ahead, ahead)) return;
    if (state is! EpisodesInitial) return;
    switch (result) {
      case Success(:final value):
        emit(
          EpisodesInitial(
            contentUrl: contentUrl,
            provider: provider,
            prepared: value,
          ),
        );
        await offline?.noteEpisodes(value, contentUrl: contentUrl);
      case Failure():
        emit(
          EpisodesInitial(
            contentUrl: contentUrl,
            provider: provider,
            failed: true,
          ),
        );
    }
  }

  Future<void> _onLoad(EpisodesLoad event, Emitter<EpisodesState> emit) async {
    // A load that was cancelled, or overtaken by the next one, says nothing.
    final run = ++_run;
    void send(EpisodesState next) {
      if (run == _run) emit(next);
    }

    final EpisodesLoad(:contentUrl, :provider, :again) = event;
    final ahead = again ? null : _aheadFor(contentUrl, provider);
    final ready = ahead?.answeredAt != null;
    if (!ready) send(const EpisodesLoading());
    final saved = offline?.get(contentUrl);
    final usable = saved != null && saved.episodes.isNotEmpty ? saved : null;
    if (usable != null && await (isOffline?.call() ?? Future.value(false))) {
      send(EpisodesLoaded(usable.toPlayback(), offline: true));
      return;
    }
    final asked = ahead ?? _ask(contentUrl, provider);
    switch (await asked.answer) {
      case Success(:final value):
        // A film's links may work only once.
        if (run == _run && !value.isSerial && identical(_ahead, asked)) {
          _ahead = null;
        }
        send(EpisodesLoaded(value));
        if (!ready) {
          await offline?.noteEpisodes(value, contentUrl: contentUrl);
        }
      case Failure(:final error):
        if (usable != null) {
          send(EpisodesLoaded(usable.toPlayback(), offline: true));
          return;
        }
        send(EpisodesError(error.toString().replaceFirst('Exception: ', '')));
    }
  }
}

class _Ahead {
  _Ahead(this.contentUrl, this.provider, this.answer);

  final String contentUrl;
  final String? provider;
  final Future<Result<PlaybackEntity>> answer;

  /// Null while the source is still being asked.
  DateTime? answeredAt;
}
