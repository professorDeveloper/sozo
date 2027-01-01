// A challenge went out as a soplay:// address nothing opens, and from the
// result page with no address at all.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/features/trivia/domain/entities/actor_ref_entity.dart';
import 'package:soplay/features/trivia/domain/entities/challenge_entity.dart';
import 'package:soplay/features/trivia/domain/entities/trivia_result_entity.dart';
import 'package:soplay/features/trivia/domain/repositories/trivia_repository.dart';
import 'package:soplay/features/trivia/domain/usecases/create_challenge_usecase.dart';
import 'package:soplay/features/trivia/presentation/pages/result_page.dart';

class _Repo implements TriviaRepository {
  String? round;

  @override
  Future<Result<ChallengeEntity>> createChallenge({
    String? mode,
    int? actorId,
    String? kind,
    String? roundId,
  }) async {
    round = roundId;
    return const Success(
      ChallengeEntity(
        code: 'K7M2QPX',
        mode: 'fan_test',
        deepLink: 'soplay://trivia/challenge/K7M2QPX',
        webLink: '',
        creatorUsername: '',
        participants: [],
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  testWidgets('the result page sends a link to the clips just played', (
    tester,
  ) async {
    final repo = _Repo();
    getIt.registerFactory(() => CreateChallengeUseCase(repo));
    addTearDown(getIt.reset);
    String? shared;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/share'),
      (call) async {
        shared = (call.arguments as Map)['text'] as String?;
        return 'ok';
      },
    );
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(
        home: ResultPage(
          result: TriviaResultEntity(
            score: 900,
            fandomPercent: 60,
            rank: 3,
            correctCount: 6,
            totalClips: 10,
          ),
          actor: ActorRefEntity(
            id: 7,
            kind: 'person',
            name: 'Sam',
            profileUrl: '',
          ),
          roundId: 'r1',
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('trivia.challenge_friend'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(repo.round, 'r1');
    expect(shared, endsWith('https://sozo.azamov.me/trivia/challenge/K7M2QPX'));
  });
}
