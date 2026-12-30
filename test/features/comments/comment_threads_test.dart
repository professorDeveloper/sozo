// Which address a title's comments are written under, and which are shown.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/comments/domain/comment_thread.dart';
import 'package:soplay/features/comments/domain/entities/comment_author.dart';
import 'package:soplay/features/comments/domain/entities/comment_entity.dart';
import 'package:soplay/features/comments/domain/entities/comment_list.dart';
import 'package:soplay/features/comments/domain/entities/like_result.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/presentation/blocs/comments_bloc/comments_bloc.dart';
import 'package:soplay/features/comments/presentation/widgets/comments_panel.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_comments_tab.dart';

const CommentThread _catalogue = (
  provider: 'cat:anilist',
  contentUrl: 'https://anilist.co/anime/21',
);
const CommentThread _source = (provider: 'src', contentUrl: 'https://src/one');

/// A server that keeps what is posted, filed by address.
class _Server implements CommentsRepository {
  final comments = <CommentEntity>[];
  final asked = <CommentThread>[];
  final down = <CommentThread>{};
  int pageSize = 20;
  Completer<Result<LikeResult>>? like;
  int _ids = 0;
  final _start = DateTime.now().subtract(const Duration(hours: 40));

  CommentEntity add(
    CommentThread at,
    String text, {
    required int hour,
    String? parentId,
    int replies = 0,
  }) {
    final written = _start.add(Duration(hours: hour));
    final comment = CommentEntity(
      id: 'c${_ids++}',
      provider: at.provider,
      contentUrl: at.contentUrl,
      text: text,
      parentId: parentId,
      user: const CommentAuthor(id: 'u1', username: 'me'),
      likeCount: 0,
      likedByMe: false,
      edited: false,
      replyCount: replies,
      createdAt: written,
      updatedAt: written,
    );
    comments.add(comment);
    return comment;
  }

  @override
  Future<Result<CommentList>> getComments({
    required String provider,
    required String contentUrl,
    int page = 1,
    int limit = 20,
  }) async {
    final at = (provider: provider, contentUrl: contentUrl);
    asked.add(at);
    if (down.contains(at)) return Failure(Exception('no route to host'));
    final all = [
      for (final c in comments)
        if (c.isTopLevel &&
            c.provider == provider &&
            c.contentUrl == contentUrl)
          c,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return Success(
      CommentList(
        items: all.skip((page - 1) * pageSize).take(pageSize).toList(),
        page: page,
        totalPages: (all.length / pageSize).ceil().clamp(1, 1000),
        total: all.length,
      ),
    );
  }

  @override
  Future<Result<CommentList>> getReplies({
    required String parentId,
    int page = 1,
    int limit = 20,
  }) async {
    final all = comments.where((c) => c.parentId == parentId).toList();
    return Success(
      CommentList(items: all, page: 1, totalPages: 1, total: all.length),
    );
  }

  @override
  Future<Result<CommentEntity>> create({
    required String provider,
    required String contentUrl,
    required String text,
    String? parentId,
  }) async {
    final parent = comments.where((c) => c.id == parentId).firstOrNull;
    if (parent != null &&
        (parent.provider != provider || parent.contentUrl != contentUrl)) {
      return Failure(Exception('the parent is on another title'));
    }
    return Success(
      add(
        (provider: provider, contentUrl: contentUrl),
        text,
        hour: 30,
        parentId: parentId,
      ),
    );
  }

  @override
  Future<Result<LikeResult>> toggleLike(String id) =>
      (like = Completer()).future;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Hive implements HiveService {
  @override
  Map<String, String> catalogueLinks = {};
  @override
  bool get isLoggedIn => true;
  @override
  UserModel? getUser() => UserModel(id: 'u1', username: 'me', email: 'a@b.c');
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Server server;
  late CommentsBloc bloc;

  setUp(() async {
    await getIt.reset();
    server = _Server();
    bloc = CommentsBloc(repository: server, hiveService: _Hive());
  });
  tearDown(() async {
    await bloc.close();
    await getIt.reset();
  });

  Future<void> send(CommentsEvent event) async {
    bloc.add(event);
    await pumpEventQueue();
  }

  List<String> shown() => [for (final c in bloc.state.items) c.text];

  CommentsInit init({List<CommentThread> also = const []}) => CommentsInit(
    provider: _catalogue.provider,
    contentUrl: _catalogue.contentUrl,
    also: also,
  );

  group('a catalogue title', () {
    test('keeps its thread when the source is found', () async {
      server.add(_source, 'from the source', hour: 1);
      await send(init());
      await send(const CommentsCreate(text: 'written early'));

      await send(init(also: [_source]));
      expect(shown(), ['written early', 'from the source']);
      expect(bloc.state.total, 2);

      await send(const CommentsCreate(text: 'written late'));
      expect(shown().first, 'written late');
      expect(server.comments.last.provider, _catalogue.provider);
      expect(server.comments.last.contentUrl, _catalogue.contentUrl);
    });

    test('only what is missing is read when the source is found', () async {
      await send(init());
      server.asked.clear();
      await send(init(also: [_source]));
      expect(server.asked, [_source]);
    });

    test('a change of source takes the old source out of the list', () async {
      const other = (provider: 'other', contentUrl: 'https://other/one');
      server
        ..add(_catalogue, 'own', hour: 3)
        ..add(_source, 'first source', hour: 2)
        ..add(other, 'second source', hour: 1);
      await send(init(also: [_source]));
      await send(init(also: [other]));
      expect(shown(), ['own', 'second source']);
      expect(bloc.state.total, 2);
    });

    test('a reply goes where its parent is', () async {
      final parent = server.add(_source, 'from the source', hour: 1);
      await send(init(also: [_source]));
      await send(CommentsCreate(text: 'an answer', parent: parent));
      expect(bloc.state.error, isNull);
      expect(server.comments.last.parentId, parent.id);
      expect(server.comments.last.provider, _source.provider);
      expect(bloc.state.items.single.replyCount, 1);
    });

    test('both threads are read to their end, each comment once', () async {
      server.pageSize = 2;
      for (var i = 1; i <= 5; i++) {
        server.add(_source, 's$i', hour: i);
      }
      server.add(_catalogue, 'own', hour: 4);
      await send(init(also: [_source]));
      while (bloc.state.hasMore) {
        await send(const CommentsLoadMore());
      }
      expect(shown().toSet(), {'own', 's1', 's2', 's3', 's4', 's5'});
      expect(shown(), hasLength(6));
      expect(bloc.state.total, 6);
    });
  });

  test('a thread that did not load is said, and read again alone', () async {
    server
      ..add(_catalogue, 'own', hour: 2)
      ..add(_source, 'from the source', hour: 1);
    server.down.add(_source);
    await send(init(also: [_source]));
    expect(shown(), ['own']);
    expect(bloc.state.loadFailed, isTrue);
    expect(bloc.state.hasMore, isTrue);

    server.down.clear();
    server.asked.clear();
    await send(init(also: [_source]));
    expect(server.asked, [_source]);
    expect(shown(), ['own', 'from the source']);
    expect(bloc.state.loadFailed, isFalse);
  });

  test('a comment posted while a like is out stays in the list', () async {
    final liked = server.add(_catalogue, 'old', hour: 1);
    await send(init());
    await send(CommentsToggleLike(liked.id));
    await send(const CommentsCreate(text: 'new'));
    server.like!.complete(Success(const LikeResult(liked: true, likeCount: 4)));
    await pumpEventQueue();
    expect(shown(), ['new', 'old']);
    expect(bloc.state.items.last.likeCount, 4);
  });

  test('a like that fails is taken back, and only the like', () async {
    final liked = server.add(_catalogue, 'old', hour: 1);
    await send(init());
    await send(CommentsToggleLike(liked.id));
    expect(bloc.state.items.single.likedByMe, isTrue);
    await send(const CommentsCreate(text: 'new'));
    server.like!.complete(Failure(Exception('no')));
    await pumpEventQueue();
    expect(shown(), ['new', 'old']);
    expect(bloc.state.items.last.likedByMe, isFalse);
    expect(bloc.state.items.last.likeCount, 0);
  });

  group('the tab', () {
    late _Hive hive;

    setUp(() {
      hive = _Hive();
      getIt
        ..registerSingleton<HiveService>(hive)
        ..registerFactory<CommentsBloc>(
          () => CommentsBloc(repository: server, hiveService: hive),
        );
    });

    Future<CommentsPanel> pump(
      WidgetTester tester,
      CommentThread page, {
      RecordInfo? record,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DetailCommentsTab(
              provider: page.provider,
              contentUrl: page.contentUrl,
              record: record,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<CommentsPanel>(find.byType(CommentsPanel));
    }

    final record = RecordInfo(
      catalogueId: _catalogue.provider,
      contentUrl: _catalogue.contentUrl,
    );

    testWidgets('writes under the catalogue and shows the source too', (
      tester,
    ) async {
      final panel = await pump(tester, _source, record: record);
      expect(panel.provider, _catalogue.provider);
      expect(panel.contentUrl, _catalogue.contentUrl);
      expect(panel.also, [_source]);
    });

    testWidgets('a title opened from a list shows its catalogue thread', (
      tester,
    ) async {
      hive.catalogueLinks = {
        '${_catalogue.provider}|${_catalogue.contentUrl}': CatalogueLink(
          providerId: _source.provider,
          providerName: 'Source',
          contentUrl: _source.contentUrl,
        ).encode(),
        'cat:tmdb|https://www.themoviedb.org/tv/1': CatalogueLink(
          providerId: _source.provider,
          providerName: 'Source',
          contentUrl: '${_source.contentUrl}-hundred',
        ).encode(),
      };
      final panel = await pump(tester, _source);
      expect(panel.provider, _source.provider);
      expect(panel.also, [_catalogue]);
    });

    testWidgets('a comment being written survives the source being found', (
      tester,
    ) async {
      server.add(_source, 'from the source', hour: 1);
      await pump(tester, _catalogue, record: record);
      await tester.enterText(find.byType(TextField), 'half a thou');
      await pump(tester, _source, record: record);
      expect(find.text('from the source'), findsOneWidget);
      expect(find.text('half a thou'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'half a thought');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(server.comments.last.text, 'half a thought');
      expect(server.comments.last.provider, _catalogue.provider);
    });

    testWidgets('a thread that failed to load offers it again', (tester) async {
      server
        ..add(_source, 'from the source', hour: 1)
        ..down.add(_source);
      await pump(tester, _source);
      expect(find.text('comments.empty_title'), findsNothing);
      expect(find.text('comments.load_failed'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      server.down.clear();
      await tester.tap(find.text('general.retry'));
      await tester.pumpAndSettle();
      expect(find.text('from the source'), findsOneWidget);
      expect(find.text('comments.load_failed'), findsNothing);
    });

    testWidgets('a thread with nobody in it still says so', (tester) async {
      await pump(tester, _source);
      expect(find.text('comments.empty_title'), findsOneWidget);
      expect(find.text('general.retry'), findsNothing);
    });
  });
}
