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

  /// How long a list fetched ahead still answers a tap: a film's carries links
  /// that run out.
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

  Future<void> _onPrepare(
    EpisodesPrepare event,
    Emitter<EpisodesState> emit,
  ) async {
    if (!event.again && _aheadFor(event.contentUrl, event.provider) != null) {
      return;
    }
    final ahead = _ahead = _Ahead(
      event.contentUrl,
      event.provider,
      useCase(event.contentUrl, provider: event.provider),
    );
    final result = await ahead.answer;
    if (!identical(_ahead, ahead)) return;
    switch (result) {
      case Success(:final value):
        ahead.answeredAt = DateTime.now();
        if (state is EpisodesInitial) emit(EpisodesInitial(prepared: value));
        await offline?.noteEpisodes(value, contentUrl: event.contentUrl);
      case Failure():
        _ahead = null;
        if (state is EpisodesInitial) {
          emit(const EpisodesInitial(failed: true));
        }
    }
  }

  Future<void> _onLoad(EpisodesLoad event, Emitter<EpisodesState> emit) async {
    // A load that was cancelled, or overtaken by the next one, says nothing.
    final run = ++_run;
    void send(EpisodesState next) {
      if (run == _run) emit(next);
    }

    final ahead = _aheadFor(event.contentUrl, event.provider);
    if (ahead?.answeredAt != null) {
      final ready = await ahead!.answer;
      if (ready is Success<PlaybackEntity>) {
        send(EpisodesLoaded(ready.value));
        return;
      }
    }

    send(const EpisodesLoading());
    final saved = offline?.get(event.contentUrl);
    final usable = saved != null && saved.episodes.isNotEmpty ? saved : null;
    if (usable != null && await (isOffline?.call() ?? Future.value(false))) {
      send(EpisodesLoaded(usable.toPlayback(), offline: true));
      return;
    }
    final result =
        await (ahead?.answer ??
            useCase(event.contentUrl, provider: event.provider));
    switch (result) {
      case Success(:final value):
        send(EpisodesLoaded(value));
        await offline?.noteEpisodes(value, contentUrl: event.contentUrl);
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
