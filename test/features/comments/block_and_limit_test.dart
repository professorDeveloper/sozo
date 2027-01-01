import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/comments/domain/entities/comment_author.dart';
import 'package:soplay/features/comments/domain/entities/comment_entity.dart';
import 'package:soplay/features/comments/domain/entities/comment_list.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/presentation/blocs/comments_bloc/comments_bloc.dart';
import 'package:soplay/features/comments/presentation/widgets/comment_compose.dart';

CommentEntity _comment(String id, String user, {String? parent, int replies = 0}) =>
    CommentEntity(
      id: id,
      provider: 'p',
      contentUrl: 'u',
      text: id,
      parentId: parent,
      user: CommentAuthor(id: user, username: user),
      likeCount: 0,
      likedByMe: false,
      edited: false,
      replyCount: replies,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

class _Repo implements CommentsRepository {
  @override
  Future<Result<CommentList>> getComments({
    required String provider,
    required String contentUrl,
    int page = 1,
    int limit = 20,
  }) async => Success(
    CommentList(
      items: [_comment('a', 'ali', replies: 2), _comment('b', 'rude')],
      page: 1,
      totalPages: 1,
      total: 2,
    ),
  );

  @override
  Future<Result<CommentList>> getReplies({
    required String parentId,
    int page = 1,
    int limit = 20,
  }) async => Success(
    CommentList(
      items: [
        _comment('r1', 'rude', parent: 'a'),
        _comment('r2', 'vali', parent: 'a'),
      ],
      page: 1,
      totalPages: 1,
      total: 2,
    ),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Hive implements HiveService {
  @override
  bool get isLoggedIn => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a blocked author leaves the thread, replies included', () async {
    final bloc = CommentsBloc(repository: _Repo(), hiveService: _Hive());
    addTearDown(bloc.close);
    bloc.add(const CommentsInit(provider: 'p', contentUrl: 'u'));
    await Future<void>.delayed(Duration.zero);
    bloc.add(const CommentsToggleReplies('a'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(bloc.state.repliesByParent['a'], hasLength(2));

    bloc.add(const CommentsAuthorBlocked('rude'));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(bloc.state.items.map((c) => c.id), ['a']);
    expect(bloc.state.repliesByParent['a']!.map((c) => c.id), ['r2']);
    expect(bloc.state.items.single.replyCount, 1);
    expect(bloc.state.total, 1);
  });

  testWidgets('a comment stops at the length the server takes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommentCompose(
            enabled: true,
            submitting: false,
            onSubmit: (_) async {},
          ),
        ),
      ),
    );
    String text() =>
        tester.widget<TextField>(find.byType(TextField)).controller!.text;

    await tester.enterText(find.byType(TextField), 'x' * 100);
    await tester.pump();
    expect(find.textContaining('/250'), findsNothing);

    await tester.enterText(find.byType(TextField), 'x' * 900);
    await tester.pump();
    expect(text().length, 250);
    expect(find.text('250/250'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'x${'👩‍👩‍👧' * 60}');
    await tester.pump();
    expect(text().length, lessThanOrEqualTo(250));
    expect(text().endsWith('👩‍👩‍👧'), isTrue);
  });

  testWidgets('the comment box buttons can be hit and heard', (tester) async {
    final semantics = tester.ensureSemantics();
    var cancelled = false;
    String? sent;
    final spoiler = ValueNotifier(false);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CommentCompose(
            enabled: true,
            submitting: false,
            replyTarget: 'sam',
            spoiler: spoiler,
            onCancel: () => cancelled = true,
            onSubmit: (text) async => sent = text,
          ),
        ),
      ),
    );
    await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

    await tester.tap(find.byTooltip('general.cancel'));
    expect(cancelled, isTrue);
    await tester.tap(find.text('comments.spoiler'));
    expect(spoiler.value, isTrue);
    await tester.enterText(find.byType(TextField), 'nice');
    await tester.tap(find.byTooltip('support.send'));
    await tester.pumpAndSettle();
    expect(sent, 'nice');
    semantics.dispose();
  });
}
