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
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/my_list_search.dart';
import 'package:soplay/features/my_list/domain/usecases/get_favorites_usecase.dart';
import 'package:soplay/features/my_list/presentation/pages/my_list_page.dart';
import 'package:soplay/features/my_list/presentation/widgets/favorite_card.dart';
import 'package:soplay/features/trakt/data/trakt_link_store.dart';

FavoriteEntity _item(String title, {String provider = 'src'}) => FavoriteEntity(
  provider: provider,
  contentUrl: 'https://a/$title',
  title: title,
  thumbnail: '',
);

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
      ]) {
        await Hive.openBox(box, bytes: Uint8List(0));
      }
      local = MyListLocalDataSource();
      getIt
        ..registerSingleton<NavController>(NavController())
        ..registerSingleton<MyListLocalDataSource>(local)
        ..registerSingleton<PrivateListService>(PrivateListService())
        ..registerSingleton<GetFavoritesUseCase>(_Favorites(local))
        ..registerSingleton<AnilistLinkStore>(AnilistLinkStore())
        ..registerSingleton<MalLinkStore>(MalLinkStore())
        ..registerSingleton<TraktLinkStore>(TraktLinkStore());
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
