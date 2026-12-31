// Folders on the page of My List and in the sheet that fills them, in the
// languages and text sizes that break rows first.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/widgets/app_chip.dart';
import 'package:soplay/core/widgets/new_mark.dart';
import 'package:soplay/core/widgets/sheet_check.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_event.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_save_sheet.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/get_favorites_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/my_list/presentation/pages/my_list_page.dart';
import 'package:soplay/features/my_list/presentation/widgets/add_to_folder_sheet.dart';
import 'package:soplay/features/my_list/presentation/widgets/favorite_card.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_bar.dart';
import 'package:soplay/features/my_list/presentation/widgets/folder_choices.dart';
import 'package:soplay/features/my_list/presentation/widgets/my_list_header.dart';
import 'package:soplay/features/my_list/presentation/widgets/my_list_state_views.dart';
import 'package:soplay/features/tracker/data/release_feed_store.dart';
import 'package:soplay/features/trakt/data/trakt_link_store.dart';
import 'package:soplay/features/user_lists/data/datasources/user_lists_remote_data_source.dart';
import 'package:soplay/features/user_lists/data/repositories/user_lists_repository_impl.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

FavoriteEntity _item(String title) => FavoriteEntity(
  provider: 'src',
  contentUrl: 'https://a/$title',
  title: title,
  thumbnail: '',
);

FolderItem _in(String title) =>
    (provider: 'src', contentUrl: 'https://a/$title');

class _Translations extends AssetLoader {
  const _Translations();
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(
            File(
              'assets/translations/${locale.languageCode}.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
}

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
    await getIt<ListFolderStore>().removeTitle(contentUrl);
    return Success<void>(null);
  }

  @override
  Future<Result<List<FavoriteEntity>>> getFavorites() async =>
      Success(local.getAll());
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Favorites implements GetFavoritesUseCase {
  _Favorites(this.local);
  final MyListLocalDataSource local;
  bool fails = false;
  @override
  Future<Result<List<FavoriteEntity>>> call() async =>
      fails ? Failure(Exception('No answer')) : Success(local.getAll());
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late MyListLocalDataSource local;
  late ListFolderStore store;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    EasyLocalization.logger.enableBuildModes = [];
  });

  setUp(() async {
    await getIt.reset();
    ProfileScope.reset();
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
    var now = 1000;
    store = ListFolderStore(clock: () => now++);
    getIt
      ..registerSingleton<NavController>(NavController())
      ..registerSingleton<MyListLocalDataSource>(local)
      ..registerSingleton<ListFolderStore>(store)
      ..registerSingleton<PrivateListService>(PrivateListService())
      ..registerSingleton<GetFavoritesUseCase>(_Favorites(local))
      ..registerSingleton<AddFavoriteUseCase>(
        AddFavoriteUseCase(_LocalOnly(local)),
      )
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

  Future<void> show(
    WidgetTester tester,
    Widget home, {
    String language = 'en',
    double text = 1,
    Size size = const Size(360, 740),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: [Locale(language)],
        startLocale: Locale(language),
        path: 'assets/translations',
        assetLoader: const _Translations(),
        saveLocale: false,
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(text)),
              child: child!,
            ),
            home: home,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> save(List<String> titles) async {
    for (final title in titles) {
      await local.add(_item(title));
    }
  }

  Finder chip(String label) => find.widgetWithText(AppChip, label);

  Finder inChip(String label, String text) =>
      find.descendant(of: chip(label), matching: find.text(text));

  Widget opener({List<String> names = const []}) => Scaffold(
    body: Center(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              showAddToFolder(context, title: _item('Frieren'), names: names),
          child: const Text('open'),
        ),
      ),
    ),
  );

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  group('My List', () {
    testWidgets('without folders offers only a new one', (tester) async {
      await save(['A']);
      await show(tester, const MyListPage());
      final bar = find.byType(FolderBar);
      expect(
        find.descendant(of: bar, matching: find.byType(AppChip)),
        findsOneWidget,
      );
      expect(chip('New folder'), findsOneWidget);
    });

    testWidgets('a new folder opens, and says how to fill it', (tester) async {
      await save(['A']);
      await show(tester, const MyListPage());
      await tester.tap(chip('New folder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), ' Winter ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(store.folders().single.name, 'Winter');
      expect(inChip('Winter', '0'), findsOneWidget);
      expect(find.byType(FavoriteCard), findsNothing);
      expect(find.textContaining('Nothing in this folder yet'), findsOneWidget);
    });

    testWidgets('a folder narrows the page, All brings it back', (
      tester,
    ) async {
      await save(['A', 'B', 'C']);
      final folder = await store.create('Winter', withItem: _in('A'));
      await store.put(folder!.id, _in('C'));
      await store.put(folder.id, _in('Not saved any more'));
      await show(tester, const MyListPage());
      expect(inChip('Winter', '2'), findsOneWidget);

      await tester.tap(chip('Winter'));
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsNWidgets(2));
      expect(find.text('B'), findsNothing);

      await tester.tap(chip('All').first);
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsNWidgets(3));
    });

    testWidgets('search looks inside the folder', (tester) async {
      await save([for (var i = 0; i < 14; i++) 'Title $i']);
      final folder = await store.create('Winter', withItem: _in('Title 1'));
      await store.put(folder!.id, _in('Title 2'));
      await show(tester, const MyListPage());
      await tester.tap(chip('Winter'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'title 1');
      await tester.pumpAndSettle();
      expect(find.byType(FavoriteCard), findsOneWidget);
    });

    testWidgets('a private title is not counted, nor shown', (tester) async {
      await save(['A', 'Secret']);
      final folder = await store.create('Winter', withItem: _in('A'));
      await store.put(folder!.id, _in('Secret'));
      await getIt<PrivateListService>().add(_item('Secret'));
      await show(tester, const MyListPage());
      expect(inChip('Winter', '1'), findsOneWidget);
      await tester.tap(chip('Winter'));
      await tester.pumpAndSettle();
      expect(find.text('Secret'), findsNothing);
    });

    testWidgets('holding a folder renames it', (tester) async {
      await save(['A']);
      await store.create('Winter');
      await store.create('Summer');
      await show(tester, const MyListPage());
      await tester.longPress(chip('Winter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rename folder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'summer');
      await tester.pumpAndSettle();
      expect(
        find.text('You already have a folder with this name.'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), 'Autumn');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(chip('Autumn'), findsOneWidget);
      expect(chip('Winter'), findsNothing);
    });

    testWidgets('the … deletes the open one, and its titles stay', (
      tester,
    ) async {
      await save(['A', 'B']);
      await store.create('Winter', withItem: _in('A'));
      await show(tester, const MyListPage());
      await tester.tap(chip('Winter'));
      await tester.pumpAndSettle();
      final more = find.descendant(
        of: chip('Winter'),
        matching: find.byIcon(Icons.more_horiz_rounded),
      );
      expect(
        tester
            .getSize(
              find.ancestor(of: more, matching: find.byType(InkResponse)).first,
            )
            .width,
        greaterThanOrEqualTo(44),
      );
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete folder'));
      await tester.pumpAndSettle();
      expect(find.text('Its titles stay in My List.'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(chip('Winter'), findsNothing);
      expect(find.byType(FavoriteCard), findsNWidgets(2));
    });

    for (final (language, text) in [
      ('en', 1.6),
      ('de', 1.6),
      ('ar', 1.0),
      ('ar', 1.6),
      ('uz', 1.6),
    ]) {
      testWidgets('holds together in $language at $text', (tester) async {
        await save(['A', 'B']);
        final long = 'Q' * ListFolder.maxName;
        final folder = await store.create(long, withItem: _in('A'));
        await store.create('Empty');
        await show(tester, const MyListPage(), language: language, text: text);
        expect(tester.takeException(), isNull);
        expect(
          tester.getRect(find.byType(FolderBar)).top,
          greaterThanOrEqualTo(
            tester
                .getRect(
                  find
                      .descendant(
                        of: find.byType(MyListHeader),
                        matching: find.byType(Row),
                      )
                      .first,
                )
                .bottom,
          ),
        );
        expect(
          Directionality.of(tester.element(find.byType(FolderBar))),
          language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        await tester.tap(chip(long));
        await tester.pumpAndSettle();
        expect(find.byType(FavoriteCard), findsOneWidget);
        await tester.longPress(chip(long));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'empty');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(store.folders().first.id, folder!.id);
      });
    }
  });

  group('with a remote', () {
    setUp(() => debugSetTvPlatform(true));
    tearDown(() => debugSetTvPlatform(false));

    testWidgets('OK opens a folder, holding it brings its menu', (
      tester,
    ) async {
      final folder = await store.create('Winter');
      String? picked;
      await show(
        tester,
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => FolderBar(
              store: store,
              folders: store.folders(),
              countOf: (_) => 0,
              picked: picked,
              onPick: (id) => setState(() => picked = id),
            ),
          ),
        ),
      );
      bool onWinter() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<AppChip>()
              ?.label ==
          'Winter';
      for (var i = 0; i < 6 && !onWinter(); i++) {
        await tester.sendKeyEvent(
          i == 0 ? LogicalKeyboardKey.tab : LogicalKeyboardKey.arrowRight,
        );
        await tester.pumpAndSettle();
      }
      expect(onWinter(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(picked, folder!.id);
      expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(seconds: 1));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Rename folder'), findsOneWidget);
      expect(find.text('Delete folder'), findsOneWidget);
    });

    testWidgets('the sheet is walked and ticked', (tester) async {
      await store.create('Winter');
      await show(tester, opener());
      await openSheet(tester);
      for (var i = 0; i < 4 && store.folders().single.items.isEmpty; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        final at = FocusManager.instance.primaryFocus?.context;
        if (at?.findAncestorWidgetOfExactType<SheetCheck>() == null) continue;
        await tester.sendKeyEvent(LogicalKeyboardKey.select);
        await tester.pumpAndSettle();
      }
      expect(store.folders().single.items, [_in('Frieren')]);
    });
  });

  testWidgets('a fifty-first folder says why not on the page too', (
    tester,
  ) async {
    for (var i = 0; i < ListFolder.maxFolders; i++) {
      await store.create('F$i');
    }
    await save(['A']);
    await show(tester, const MyListPage());
    tester.widget<AppChip>(chip('New folder')).onTap!();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('50 folders at most'), findsOneWidget);
  });

  group('Add to folder', () {
    testWidgets('a tick saves the title too, and comes off again', (
      tester,
    ) async {
      await store.create('Winter');
      await store.create('Summer');
      await show(tester, opener());
      await openSheet(tester);
      await tester.tap(find.text('Winter'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Summer'));
      await tester.pumpAndSettle();
      expect(local.isFavoriteByUrl('https://a/Frieren'), isTrue);
      expect(find.byIcon(Icons.check_circle_rounded), findsNWidgets(2));

      await tester.tap(find.text('Winter'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
      expect(local.isFavoriteByUrl('https://a/Frieren'), isTrue);
    });

    testWidgets('a new folder is offered the genre, unless it is taken', (
      tester,
    ) async {
      await store.create('drama');
      await show(tester, opener(names: ['Drama', 'Fantasy']));
      await openSheet(tester);
      await tester.tap(find.text('New folder'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Fantasy'), findsOneWidget);
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(store.folders().last.name, 'Fantasy');
      expect(store.folders().last.items, [_in('Frieren')]);
      expect(local.isFavoriteByUrl('https://a/Frieren'), isTrue);
    });

    testWidgets('a full folder and a fifty-first say why not', (tester) async {
      final big = await store.create('Big');
      for (var i = 0; i < ListFolder.maxItems; i++) {
        await store.put(big!.id, _in('$i'));
      }
      for (var i = 1; i < ListFolder.maxFolders; i++) {
        await store.create('F$i');
      }
      await show(tester, opener());
      await openSheet(tester);
      expect(find.textContaining('This folder is full'), findsOneWidget);
      expect(find.textContaining('50 folders at most'), findsOneWidget);
      await tester.tap(find.text('Big'));
      await tester.tap(find.text('New folder'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(local.getAll(), isEmpty);
    });

    for (final (language, text) in [
      ('en', 1.6),
      ('ar', 1.0),
      ('ar', 1.6),
      ('ru', 1.6),
    ]) {
      testWidgets('holds together in $language at $text', (tester) async {
        for (var i = 0; i < 20; i++) {
          await store.create('${'Q' * 36} $i');
        }
        await show(tester, opener(), language: language, text: text);
        await openSheet(tester);
        expect(tester.takeException(), isNull);
        final row = find.byType(SheetCheck).first;
        expect(tester.getSize(row).height, greaterThanOrEqualTo(44));
        final name = tester.getCenter(
          find.descendant(
            of: row,
            matching: find.byIcon(Icons.folder_outlined),
          ),
        );
        expect(name.dx > 180, language == 'ar');
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(store.folders().first.items, [_in('Frieren')]);
      });
    }
  });

  group('the Save sheet', () {
    late FavoriteBloc saved;

    void read() => saved.add(
      const FavoriteLoad(
        contentUrl: 'https://a/Frieren',
        provider: 'src',
        isFavorited: false,
      ),
    );

    Future<void> openSaveSheet(
      WidgetTester tester, {
      String language = 'en',
      double text = 1,
      List<String> names = const [],
    }) async {
      final repository = _LocalOnly(local);
      // Made here, so that its events run on the test's clock.
      saved = FavoriteBloc(
        addFavorite: AddFavoriteUseCase(repository),
        removeFavorite: RemoveFavoriteUseCase(repository),
        local: local,
      );
      addTearDown(saved.close);
      read();
      final title = _item('Frieren');
      await show(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDetailSaveSheet(
                context,
                entity: title,
                saved: saved,
                showFollow: true,
                following: false,
                folders: FolderChoices(
                  title: title,
                  names: names,
                  folds: true,
                  onChanged: read,
                ),
                onToggleMyList: () => saved.add(
                  FavoriteToggle(
                    contentUrl: title.contentUrl,
                    provider: title.provider,
                    title: title.title,
                    thumbnail: '',
                  ),
                ),
                onToggleFollow: () {},
                onMoveToPrivate: () {},
                onPrivateActions: () {},
              ),
              child: const Text('open'),
            ),
          ),
        ),
        language: language,
        text: text,
      );
      await openSheet(tester);
    }

    bool ticked(WidgetTester tester, String label) => tester
        .widget<SheetCheck>(find.widgetWithText(SheetCheck, label))
        .checked;

    testWidgets('a folder ticked there ticks My List too, signed out', (
      tester,
    ) async {
      await store.create('Winter');
      await openSaveSheet(tester);
      expect(ticked(tester, 'My List'), isFalse);
      await tester.tap(find.text('Winter'));
      await tester.pumpAndSettle();
      expect(ticked(tester, 'Winter'), isTrue);
      expect(ticked(tester, 'My List'), isTrue);
      expect(local.isFavoriteByUrl('https://a/Frieren'), isTrue);

      await tester.tap(find.text('My List'));
      await tester.pumpAndSettle();
      expect(ticked(tester, 'Winter'), isFalse);
      expect(store.folders().single.items, isEmpty);
    });

    testWidgets('without a folder it asks what the first is called', (
      tester,
    ) async {
      await Hive.box(
        AppConstants.settingsBox,
      ).put(AppConstants.whatsNewVersionKey, '3.2.1');
      await openSaveSheet(tester, names: ['Fantasy']);
      expect(find.byType(NewBadge), findsOneWidget);
      expect(find.text('NEW'), findsOneWidget);
      await tester.tap(find.text('Add to folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create'));
      await tester.pumpAndSettle();
      expect(store.folders().single.name, 'Fantasy');
      expect(ticked(tester, 'Fantasy'), isTrue);
      expect(ticked(tester, 'My List'), isTrue);
      expect(find.text('NEW'), findsNothing);
    });

    testWidgets('many folders wait behind one row that names the right ones', (
      tester,
    ) async {
      for (var i = 0; i < 30; i++) {
        await store.create('F$i', withItem: i < 2 ? _in('Frieren') : null);
      }
      await openSaveSheet(tester);
      expect(find.widgetWithText(SheetCheck, 'F0'), findsNothing);
      expect(find.text('F0, F1'), findsOneWidget);
      await tester.tap(find.text('Add to folder'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(SheetCheck, 'F0'), findsOneWidget);
      expect(find.text('New folder'), findsOneWidget);
      expect(find.text('F0, F1'), findsNothing);
    });

    testWidgets('a private title is offered no folder', (tester) async {
      await store.create('Winter');
      await getIt<PrivateListService>().add(_item('Frieren'));
      await openSaveSheet(tester);
      expect(find.text('Add to folder'), findsNothing);
      expect(find.text('Winter'), findsNothing);
    });

    for (final (language, text) in [('ru', 1.6), ('ar', 1.6), ('uz', 1.6)]) {
      testWidgets('holds together in $language at $text', (tester) async {
        for (var i = 0; i < 6; i++) {
          await store.create('${'Q' * 36} $i', withItem: _in('Frieren'));
        }
        await openSaveSheet(tester, language: language, text: text);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byIcon(Icons.expand_more_rounded));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('the mark on New folder goes once it was opened', (tester) async {
    await Hive.box(
      AppConstants.settingsBox,
    ).put(AppConstants.whatsNewVersionKey, '3.2.1');
    await save(['A']);
    await show(tester, const MyListPage());
    expect(WhatsNew.isNew('list_folders'), isTrue);
    await tester.tap(chip('New folder'));
    await tester.pumpAndSettle();
    expect(WhatsNew.isNew('list_folders'), isFalse);
  });

  group('My List fits', () {
    const places = [
      ('a narrow phone', Size(320, 568), 1.6, 'ru'),
      ('a phone on its side', Size(667, 375), 1.6, 'de'),
      ('right to left', Size(360, 740), 1.6, 'ar'),
      ('a tablet', Size(1024, 1366), 1.6, 'uz'),
      ('a television', Size(960, 540), 1.0, 'tr'),
    ];
    for (final (name, size, text, language) in places) {
      testWidgets('$name with 200 long titles in many folders', (tester) async {
        debugSetTvPlatform(name == 'a television');
        addTearDown(() => debugSetTvPlatform(false));
        final titles = [
          for (var i = 0; i < 200; i++) '$i ${'Långnamn und so weiter ' * 9}',
        ];
        await save(titles);
        for (var i = 0; i < 12; i++) {
          final folder = await store.create('Folder of mine number $i');
          for (var j = i; j < 200; j += 12) {
            await store.put(folder!.id, _in(titles[j]));
          }
        }
        await show(
          tester,
          const MyListPage(),
          language: language,
          text: text,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(inChip('Folder of mine number 0', '17'), findsOneWidget);
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -60000),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(FavoriteCard), findsWidgets);
      });

      testWidgets('$name with nothing saved, and with nothing answered', (
        tester,
      ) async {
        await show(
          tester,
          const MyListPage(),
          language: language,
          text: text,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(MyListEmptyView), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        (getIt<GetFavoritesUseCase>() as _Favorites).fails = true;
        await show(
          tester,
          const MyListPage(),
          language: language,
          text: text,
          size: size,
        );
        expect(tester.takeException(), isNull);
        expect(find.byType(MyListErrorView), findsOneWidget);
      });
    }
  });
}
