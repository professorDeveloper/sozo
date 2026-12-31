// Finding a title in a long My List, by the name it was saved under or by the
// one a tracker knows it by.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/my_list_search.dart';
import 'package:soplay/features/my_list/domain/usecases/get_favorites_usecase.dart';
import 'package:soplay/features/my_list/presentation/pages/my_list_page.dart';
import 'package:soplay/features/my_list/presentation/widgets/favorite_card.dart';
import 'package:soplay/features/tracker/data/release_feed_store.dart';
import 'package:soplay/features/tracker/domain/release_entry.dart';
import 'package:soplay/features/trakt/data/trakt_link_store.dart';
import 'package:soplay/features/user_lists/data/datasources/user_lists_remote_data_source.dart';
import 'package:soplay/features/user_lists/data/repositories/user_lists_repository_impl.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

FavoriteEntity _item(String title, {String provider = 'src'}) => FavoriteEntity(
  provider: provider,
  contentUrl: 'https://a/$title',
  title: title,
  thumbnail: '',
);

class _SignedOut implements HiveService {
  @override
  bool get isLoggedIn => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoServer implements UserListsRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Favorites implements GetFavoritesUseCase {
  _Favorites(this.local);
  final MyListLocalDataSource local;
  @override
  Future<Result<List<FavoriteEntity>>> call() async => Success(local.getAll());
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  group('what matches', () {
    final list = [
      _item('Naruto Shippuden'),
      _item('Pokémon'),
      _item('Bo‘ri bolasi'),
      _item('Attack on Titan'),
      _item('進撃の巨人'),
    ];
    List<String> find(String q, {Map<String, Set<String>> names = const {}}) =>
        [for (final i in searchMyList(list, q, names: names)) i.title];

    test('any word of the title, in any order, without accents', () {
      expect(find('shippuden naruto'), ['Naruto Shippuden']);
      expect(find('pokemon'), ['Pokémon']);
      expect(find("bo'ri"), ['Bo‘ri bolasi']);
      expect(find('巨人'), ['進撃の巨人']);
      expect(find('bleach'), isEmpty);
    });

    test('an empty search is the whole list as it was', () {
      expect(searchMyList(list, '  '), same(list));
    });

    test('the name a tracker gives the same title', () {
      final names = namesByTitle([
        ('SRC', 'https://a/Attack on Titan', 'Shingeki no Kyojin'),
        ('src', 'https://a/Pokémon', ' '),
      ]);
      expect(find('shingeki', names: names), ['Attack on Titan']);
      expect(names, hasLength(1));
    });
  });

  group('on the page', () {
    late MyListLocalDataSource local;

    setUp(() async {
      await getIt.reset();
      for (final box in [
        AppConstants.settingsBox,
        AppConstants.favoritesBox,
        AppConstants.privateFavoritesBox,
        AppConstants.historyBox,
        AppConstants.userListsBox,
        AppConstants.listFoldersBox,
      ]) {
        await Hive.openBox(box, bytes: Uint8List(0));
      }
      local = MyListLocalDataSource();
      getIt
        ..registerSingleton<NavController>(NavController())
        ..registerSingleton<MyListLocalDataSource>(local)
        ..registerSingleton<PrivateListService>(PrivateListService())
        ..registerSingleton<ListFolderStore>(ListFolderStore())
        ..registerSingleton<GetFavoritesUseCase>(_Favorites(local))
        ..registerSingleton<AnilistLinkStore>(AnilistLinkStore())
        ..registerSingleton<MalLinkStore>(MalLinkStore())
        ..registerSingleton<TraktLinkStore>(TraktLinkStore())
        ..registerSingleton<HistoryService>(HistoryService())
        ..registerSingleton<ReleaseFeedStore>(ReleaseFeedStore())
        ..registerSingleton<UserListsRepository>(
          UserListsRepositoryImpl(_NoServer(), _SignedOut()),
        );
    });

    tearDown(() async {
      await getIt.reset();
      await Hive.close();
    });

    Future<void> open(WidgetTester tester, int count) async {
      for (var i = 0; i < count; i++) {
        await local.add(_item('Title $i'));
      }
      await tester.pumpWidget(const MaterialApp(home: MyListPage()));
      await tester.pumpAndSettle();
    }

    testWidgets('a short list has no field', (tester) async {
      await open(tester, myListSearchFrom - 1);
      expect(find.byType(FavoriteCard), findsWidgets);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('a long one narrows, by a tracker\'s name too', (tester) async {
      await getIt<AnilistLinkStore>().save(
        const TrackerLink(
          provider: 'src',
          contentUrl: 'https://a/Title 3',
          mediaId: 1,
          title: 'Shingeki no Kyojin',
        ),
      );
      await open(tester, myListSearchFrom);

      await tester.enterText(find.byType(TextField), 'title 7');
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsOneWidget);
      expect(find.text('Title 7'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'kyojin');
      await tester.pumpAndSettle();
      expect(find.text('Title 3'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsNothing);
      expect(find.text('my_list.search_none'), findsOneWidget);
      expect(find.text('my_list.empty_title'), findsNothing);

      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsWidgets);
    });

    testWidgets('a status narrows the list, saved or not', (tester) async {
      final lists = getIt<UserListsRepository>();
      await lists.add(UserListKind.dropped, _item('Title 1'));
      await lists.add(UserListKind.dropped, _item('Elsewhere'));
      await getIt<HistoryService>().save(
        const HistoryItem(
          contentUrl: 'https://a/Title 2',
          provider: 'src',
          title: 'Title 2',
          isSerial: true,
          episodeNumber: 1,
          positionMs: 60000,
          durationMs: 1400000,
          watchedAt: 1,
        ),
      );
      await open(tester, 3);
      expect(find.byType(FavoriteCard), findsNWidgets(3));

      await tester.tap(find.text('detail.watching'));
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsOneWidget);
      expect(find.text('Title 2'), findsOneWidget);

      await tester.dragUntilVisible(
        find.text('detail.dropped'),
        find.ancestor(
          of: find.text('detail.watching'),
          matching: find.byType(SingleChildScrollView),
        ),
        const Offset(-60, 0),
      );
      await tester.tap(find.text('detail.dropped'));
      await tester.pumpAndSettle();
      expect(find.text('Title 1'), findsOneWidget);
      expect(find.text('Elsewhere'), findsOneWidget);
      expect(find.byType(FavoriteCard), findsNWidgets(2));

      await lists.remove(UserListKind.dropped, 'https://a/Title 1');
      await lists.remove(UserListKind.dropped, 'https://a/Elsewhere');
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsNothing);
      expect(find.text('home.empty_title'), findsOneWidget);
    });

    testWidgets('a followed title says how much is new', (tester) async {
      await getIt<ReleaseFeedStore>().add(
        ReleaseEntry(
          provider: 'src',
          contentUrl: 'https://a/Title 0',
          title: 'Title 0',
          thumbnail: '',
          mode: 'video',
          episode: 6,
          fromEpisode: 5,
          at: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      await open(tester, 2);
      expect(find.text('release_notify.callout_new_episodes'), findsOneWidget);
    });

    testWidgets('the field stays while the list it narrows gets shorter', (
      tester,
    ) async {
      await open(tester, myListSearchFrom);
      await tester.enterText(find.byType(TextField), 'title 7');
      await tester.pumpAndSettle();
      await local.removeByUrl('https://a/Title 7');
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('my_list.search_none'), findsOneWidget);
    });
  });
}
