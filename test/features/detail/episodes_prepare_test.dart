// The list is fetched before Play is tapped, and Play must not fetch it again.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/blocs/episodes_bloc/episodes_bloc.dart';

class _Source implements DetailRepository {
  final answers = <Completer<Result<PlaybackEntity>>>[];

  @override
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) {
    answers.add(Completer());
    return answers.last.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _list = PlaybackEntity(
  provider: 'src',
  contentUrl: 'a',
  isSerial: true,
  episodes: [],
  videoSources: [],
  playerSrc: null,
  headers: {},
);

const _film = PlaybackEntity(
  provider: 'src',
  contentUrl: 'a',
  isSerial: false,
  episodes: [],
  videoSources: [],
  playerSrc: 'https://cdn.test/once.mp4',
  headers: {},
);

void main() {
  late _Source source;
  late EpisodesBloc bloc;
  late List<EpisodesState> states;

  setUp(() {
    source = _Source();
    bloc = EpisodesBloc(useCase: GetEpisodesUseCase(source));
    states = [];
    bloc.stream.listen(states.add);
  });
  tearDown(() => bloc.close());

  Future<void> send(EpisodesEvent event) async {
    bloc.add(event);
    await pumpEventQueue();
  }

  test('Play answers at once from what was fetched', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(const Success(_list));
    await pumpEventQueue();
    expect((states.single as EpisodesInitial).prepared, _list);

    await send(const EpisodesLoad('a', provider: 'src'));
    expect(source.answers, hasLength(1));
    expect(states.whereType<EpisodesLoading>(), isEmpty);
    expect((states.last as EpisodesLoaded).playback, _list);
  });

  test('or waits for the request that is out already', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    await send(const EpisodesLoad('a', provider: 'src'));
    expect(states.last, isA<EpisodesLoading>());
    source.answers.single.complete(const Success(_list));
    await pumpEventQueue();
    expect(states.last, isA<EpisodesLoaded>());
    expect(source.answers, hasLength(1));
  });

  test('a list of another title or source is no use', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(const Success(_list));
    await send(const EpisodesLoad('a', provider: 'other'));
    expect(source.answers, hasLength(2));
  });

  test('a failure is quiet, and Play asks again', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(Failure(Exception('down')));
    await pumpEventQueue();
    expect((states.single as EpisodesInitial).failed, isTrue);

    await send(const EpisodesLoad('a', provider: 'src'));
    expect(source.answers, hasLength(2));
  });

  test('a second failure is said as well', () async {
    for (var i = 0; i < 2; i++) {
      await send(const EpisodesPrepare('a', provider: 'src'));
      source.answers.last.complete(Failure(Exception('down')));
      await pumpEventQueue();
    }
    expect(states, hasLength(2));
  });

  test('a page built anew is given the list that is held', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(const Success(_list));
    await pumpEventQueue();
    await send(const EpisodesLoad('a', provider: 'src'));
    await send(const EpisodesReset());

    await send(const EpisodesPrepare('a', provider: 'src'));
    expect((states.last as EpisodesInitial).prepared, _list);
    expect(source.answers, hasLength(1));
  });

  test('a film is asked for every time: its links may work once', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(const Success(_film));
    await pumpEventQueue();
    await send(const EpisodesLoad('a', provider: 'src'));
    expect(source.answers, hasLength(1));
    await send(const EpisodesReset());

    await send(const EpisodesLoad('a', provider: 'src'));
    expect(source.answers, hasLength(2));
  });

  test('the answer to a Play that was cancelled is still a list', () async {
    await send(const EpisodesLoad('a', provider: 'src'));
    await send(const EpisodesReset());
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.first.complete(const Success(_list));
    await pumpEventQueue();
    expect(source.answers, hasLength(1));
    expect((states.last as EpisodesInitial).prepared, _list);
  });

  test('a refresh fetches a new one', () async {
    await send(const EpisodesPrepare('a', provider: 'src'));
    source.answers.single.complete(const Success(_list));
    await pumpEventQueue();
    await send(const EpisodesPrepare('a', provider: 'src'));
    expect(source.answers, hasLength(1));
    await send(const EpisodesPrepare('a', provider: 'src', again: true));
    expect(source.answers, hasLength(2));
  });
}
