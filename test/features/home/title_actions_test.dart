// The sheet behind a long press on a poster: what it offers for a title that
// is new, started, saved or private, and where each choice goes.
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/presentation/widgets/home_movie_section.dart';
import 'package:soplay/features/home/presentation/widgets/view_all_widgets.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/my_list/presentation/widgets/favorite_card.dart';
import 'package:soplay/features/search/presentation/widgets/search_result_card.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

class _Hive implements HiveService {
  @override
  String getCurrentProvider() => 'src';
  @override
  bool get isIncognito => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Resolver implements CatalogueResolver {
  CatalogueLink? link;
  @override
  CatalogueLink? remembered(String catalogueId, String contentUrl) => link;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Lists implements UserListsRepository {
  final kinds = <String, UserListKind>{};

  @override
  bool contains(UserListKind kind, String contentUrl) =>
      kinds[contentUrl] == kind;
  @override
  Future<Result<void>> add(UserListKind kind, FavoriteEntity entity) async {
    kinds[entity.contentUrl] = kind;
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> remove(UserListKind kind, String contentUrl) async {
    kinds.remove(contentUrl);
    return const Success<void>(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _LocalOnly implements MyListRepository {
  _LocalOnly(this.local);
  final MyListLocalDataSource local;

  @override
  Future<Result<void>> addFavorite(FavoriteEntity entity) async {
    await local.add(entity);
    return Success<void>(null);
  }

  @override
  Future<Result<void>> removeFavorite(String contentUrl) async {
    await local.removeByUrl(contentUrl);
    return Success<void>(null);
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

MovieEntity _movie({
  String url = 'https://a/show',
  String provider = 'src',
  String description = '',
}) => MovieEntity(
  externalId: '1',
  title: 'Show',
  description: description,
  slug: 'show',
  url: url,
  provider: provider,
  thumbnail: null,
  year: 2024,
  rating: 8,
  qualities: null,
  category: '',
);

void main() {
  late MyListLocalDataSource list;
  late HistoryService history;
  late _Resolver resolver;
  late List<DetailArgs> opened;
  late _Lists lists;

  setUp(() async {
    await getIt.reset();
    for (final box in [
      AppConstants.historyBox,
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
      AppConstants.listFoldersBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    list = MyListLocalDataSource();
    history = HistoryService();
    resolver = _Resolver();
    opened = [];
    lists = _Lists();
    final repository = _LocalOnly(list);
    getIt
      ..registerSingleton<HiveService>(_Hive())
      ..registerSingleton<CatalogueResolver>(resolver)
      ..registerSingleton<HistoryService>(history)
      ..registerSingleton<UserListsRepository>(lists)
      ..registerSingleton<MyListLocalDataSource>(list)
      ..registerSingleton<PrivateListService>(PrivateListService())
      ..registerSingleton<ListFolderStore>(ListFolderStore())
      ..registerSingleton<AddFavoriteUseCase>(AddFavoriteUseCase(repository))
      ..registerSingleton<RemoveFavoriteUseCase>(
        RemoveFavoriteUseCase(repository),
      );
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  Future<void> show(WidgetTester tester, Widget card) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            body: Center(child: SizedBox(width: 200, height: 420, child: card)),
          ),
        ),
        GoRoute(
          path: '/detail',
          builder: (_, state) {
            opened.add(state.extra! as DetailArgs);
            return const Scaffold(body: Text('detail page'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> hold(WidgetTester tester) async {
    await tester.longPress(find.text('Show').first);
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  HistoryItem watched({
    String url = 'https://a/show',
    String provider = 'src',
  }) => HistoryItem(
    contentUrl: url,
    provider: provider,
    title: 'Show',
    isSerial: true,
    episodeIndex: 3,
    episodeNumber: 4,
    positionMs: 1000,
    durationMs: 10000,
    watchedAt: 1,
  );

  testWidgets('says what the card knows, without markup', (tester) async {
    await show(
      tester,
      ViewAllMovieCard(movie: _movie(description: 'A <i>long</i> story.')),
    );
    await hold(tester);

    expect(find.text('A long story.'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('detail.play'), findsOneWidget);
    expect(find.text('general.share'), findsOneWidget);
  });

  testWidgets('Play opens the title and starts it', (tester) async {
    await show(tester, ViewAllMovieCard(movie: _movie(), provider: 'other'));
    await hold(tester);
    await pick(tester, 'detail.play');

    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.resumeEpisodeIndex, isNull);
    expect(opened.single.provider, 'other');
  });

  testWidgets('a started series continues where it was left', (tester) async {
    await history.save(watched());
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await hold(tester);
    await pick(tester, 'detail.continue_ep');

    expect(opened.single.autoPlay, isTrue);
    expect(opened.single.resumeEpisodeIndex, 3);
  });

  testWidgets('a catalogue title continues on the source found for it', (
    tester,
  ) async {
    resolver.link = const CatalogueLink(
      providerId: 'src',
      providerName: 'Source',
      contentUrl: 'https://a/show',
    );
    await history.save(watched());
    await show(
      tester,
      ViewAllMovieCard(
        movie: _movie(
          url: 'https://anilist.co/anime/1',
          provider: 'cat:anilist',
        ),
      ),
    );
    await hold(tester);
    await pick(tester, 'detail.continue_ep');

    expect(opened.single.contentUrl, 'https://a/show');
    expect(opened.single.provider, 'src');
  });

  testWidgets('a status is set from the sheet, shown, and cleared', (
    tester,
  ) async {
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await hold(tester);
    await pick(tester, 'my_list.set_status');
    await pick(tester, 'detail.dropped');
    expect(lists.kinds, {'https://a/show': UserListKind.dropped});

    await hold(tester);
    expect(find.text('my_list.set_status'), findsNothing);
    await pick(tester, 'detail.dropped');
    await pick(tester, 'detail.dropped');
    expect(lists.kinds, isEmpty);
  });

  testWidgets('My List goes on and off from the sheet', (tester) async {
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await hold(tester);
    await pick(tester, 'detail.add_to_my_list_action');
    expect(list.isFavorite('src', 'https://a/show'), isTrue);
    expect(find.text('detail.added_to_my_list'), findsOneWidget);

    await hold(tester);
    await pick(tester, 'detail.remove_from_my_list_action');
    expect(list.getAll(), isEmpty);
    expect(find.text('detail.removed_from_my_list'), findsOneWidget);
    expect(opened, isEmpty);
  });

  testWidgets('a folder takes the title into My List, and is named here', (
    tester,
  ) async {
    final folders = getIt<ListFolderStore>();
    await folders.create('Anime');
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await hold(tester);
    await pick(tester, 'my_list.folder_add');
    await pick(tester, 'Anime');
    expect(folders.folders().single.holds({'https://a/show'}), isTrue);
    expect(list.isFavorite('src', 'https://a/show'), isTrue);

    await tester.tapAt(const Offset(400, 10));
    await tester.pumpAndSettle();
    await hold(tester);
    expect(find.text('Anime'), findsOneWidget);
  });

  testWidgets('a private title is not offered to My List', (tester) async {
    await getIt<PrivateListService>().add(
      const FavoriteEntity(
        provider: 'src',
        contentUrl: 'https://a/show',
        title: 'Show',
        thumbnail: '',
      ),
    );
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await hold(tester);
    expect(find.text('detail.add_to_my_list_action'), findsNothing);
    expect(find.text('detail.remove_from_my_list_action'), findsNothing);
    expect(find.text('my_list.folder_add'), findsNothing);
  });

  testWidgets(
    'every kind of poster has it, and Details is the card\'s own tap',
    (tester) async {
      var taps = 0;
      final cards = <Widget>[
        SearchResultCard(movie: _movie(), onTap: () => taps++),
        SingleChildScrollView(
          child: MovieSection(
            title: 'Row',
            movies: [_movie()],
            type: '',
            slug: '',
          ),
        ),
      ];
      for (final card in cards) {
        await show(tester, card);
        await hold(tester);
        expect(find.text('player.fault.details'), findsOneWidget);
        await pick(tester, 'player.fault.details');
        await tester.pumpWidget(const SizedBox());
      }
      expect(taps, 1);
      expect(opened, hasLength(1));
      expect(opened.single.autoPlay, isFalse);
    },
  );

  testWidgets('a right click opens it on a desktop', (tester) async {
    await show(tester, ViewAllMovieCard(movie: _movie()));
    await tester.tap(find.text('Show'), buttons: kSecondaryButton);
    await tester.pumpAndSettle();
    expect(find.text('detail.play'), findsOneWidget);
  });

  testWidgets('a saved card without a handler keeps its old behaviour', (
    tester,
  ) async {
    await show(
      tester,
      FavoriteCard(
        item: const FavoriteEntity(
          provider: 'src',
          contentUrl: 'https://a/show',
          title: 'Show',
          thumbnail: '',
        ),
        onTap: () {},
      ),
    );
    await hold(tester);
    expect(find.text('detail.play'), findsNothing);
  });
}
