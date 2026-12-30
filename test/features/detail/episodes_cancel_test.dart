// A Play that was cancelled must not open anything when its answer comes.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/blocs/episodes_bloc/episodes_bloc.dart';

class _Slow implements DetailRepository {
  final answers = <String, Completer<Result<PlaybackEntity>>>{};

  @override
  Future<Result<PlaybackEntity>> getEpisodes(
    String contentUrl, {
    int page = 1,
    int size = 100,
    String sort = 'asc',
    String? provider,
    bool fresh = false,
  }) => (answers[contentUrl] = Completer()).future;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Result<PlaybackEntity> _list(String url) => Success(
  PlaybackEntity(
    provider: 'src',
    contentUrl: url,
    isSerial: true,
    episodes: const [],
    videoSources: const [],
    playerSrc: null,
    headers: const {},
  ),
);

void main() {
  late _Slow source;
  late EpisodesBloc bloc;

  setUp(() {
    source = _Slow();
    bloc = EpisodesBloc(useCase: GetEpisodesUseCase(source));
  });
  tearDown(() => bloc.close());

  test('an answer that comes after Cancel is dropped', () async {
    bloc.add(const EpisodesLoad('a', provider: 'src'));
    await pumpEventQueue();
    bloc.add(const EpisodesReset());
    await pumpEventQueue();
    source.answers['a']!.complete(_list('a'));
    await pumpEventQueue();
    expect(bloc.state, isA<EpisodesInitial>());
  });

  test('so is a failure', () async {
    bloc.add(const EpisodesLoad('a', provider: 'src'));
    await pumpEventQueue();
    bloc.add(const EpisodesReset());
    await pumpEventQueue();
    source.answers['a']!.complete(Failure(Exception('down')));
    await pumpEventQueue();
    expect(bloc.state, isA<EpisodesInitial>());
  });

  test('the next Play gets its own answer, not the cancelled one', () async {
    bloc.add(const EpisodesLoad('a', provider: 'src'));
    await pumpEventQueue();
    bloc.add(const EpisodesReset());
    bloc.add(const EpisodesLoad('b', provider: 'src'));
    await pumpEventQueue();
    source.answers['a']!.complete(_list('a'));
    await pumpEventQueue();
    expect(bloc.state, isA<EpisodesLoading>());
    source.answers['b']!.complete(_list('b'));
    await pumpEventQueue();
    expect((bloc.state as EpisodesLoaded).playback.contentUrl, 'b');
  });
}
