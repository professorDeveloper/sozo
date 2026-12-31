// Folders in My List on the device: what may be made, what follows a title
// about, and what the account's set does to them.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folders_remote_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/my_list/data/list_folder_sync.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/domain/entities/list_folder.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/private_list/data/private_mover.dart';
import 'package:soplay/features/profile/data/backup_service.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';

const _a = (provider: 'src', contentUrl: 'https://a.test/1');
const _b = (provider: 'src', contentUrl: 'https://a.test/2');
const _alias = 'https://alias.test/1';
const _title = FavoriteEntity(
  provider: 'src',
  contentUrl: 'https://a.test/1',
  title: 'Frieren',
  thumbnail: 'p',
);

class _SignedOut implements HiveService {
  @override
  bool get isLoggedIn => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Unused implements MyListRemoteDataSource, ListFoldersRemoteDataSource {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoFollows implements FollowService {
  @override
  bool isFollowed(String contentUrl) => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoLists implements UserListsRepository {
  @override
  bool contains(UserListKind kind, String contentUrl) => false;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  var now = 1000;
  late ListFolderStore store;

  setUp(() async {
    ProfileScope.reset();
    now = 1000;
    for (final box in [
      AppConstants.listFoldersBox,
      ProfileScope.boxFor(AppConstants.listFoldersBox, 'kid1'),
      AppConstants.favoritesBox,
      AppConstants.privateFavoritesBox,
      AppConstants.historyBox,
      AppConstants.settingsBox,
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    store = ListFolderStore(clock: () => now++);
  });

  tearDown(() async {
    ProfileScope.reset();
    await Hive.close();
  });

  List<String> names() => [for (final f in store.folders()) f.name];
  ListFolder only() => store.folders().single;
  Future<void> settled() => store.adopt(
    [for (final f in store.pending()) f.copyWith(synced: true)],
    sent: {for (final f in store.pending()) f.id: f.updatedAt},
  );

  group('names', () {
    test('are trimmed, and no two alike whatever their case', () async {
      final made = await store.create('  Anime   nights ');
      expect(made!.name, 'Anime nights');
      expect(store.check('ANIME NIGHTS'), FolderIssue.nameTaken);
      expect(await store.create('anime nights'), isNull);
      expect(store.check('   '), FolderIssue.blankName);
      expect(store.check('я' * 40), isNull);
      expect(store.check('я' * 41), FolderIssue.longName);
      expect(names(), ['Anime nights']);
    });

    test('a folder may change the case of its own', () async {
      final made = await store.create('anime');
      await store.create('Films');
      expect(await store.rename(made!.id, 'Anime'), isTrue);
      expect(await store.rename(made.id, 'films'), isFalse);
      expect(names(), ['Anime', 'Films']);
    });
  });

  group('limits', () {
    test('fifty folders, and a deleted one makes room', () async {
      for (var i = 0; i < ListFolder.maxFolders; i++) {
        expect(await store.create('F$i'), isNotNull);
      }
      expect(store.check('More'), FolderIssue.tooManyFolders);
      expect(await store.create('More'), isNull);
      final first = store.folders().first;
      expect(store.check('Renamed', renaming: first.id), isNull);
      await store.delete(first.id);
      expect(await store.create('More'), isNotNull);
    });

    test(
      'five hundred titles, and one already there is not one more',
      () async {
        final folder = await store.create('Big');
        for (var i = 0; i < ListFolder.maxItems; i++) {
          await store.put(folder!.id, (provider: 'src', contentUrl: 'u$i'));
        }
        expect(only().isFull, isTrue);
        expect(await store.put(folder!.id, _a), isFalse);
        expect(await store.put(folder.id, _a, urls: {'u7'}), isTrue);
        expect(only().items, hasLength(ListFolder.maxItems));
        expect(only().holds({'u7'}), isFalse);
      },
    );
  });

  test('a deleted folder is remembered for the account alone', () async {
    final folder = await store.create('Anime', withItem: _a);
    await store.delete(folder!.id);
    expect(store.folders(), isEmpty);
    final row = store.pending().single;
    expect(row.isDeleted, isTrue);
    expect(row.name, isEmpty);
    expect(row.items, isEmpty);
    expect(store.export(), isEmpty);
    expect(await store.create('anime'), isNotNull);
  });

  test('each profile has its own', () async {
    await store.create('Mine');
    ProfileScope.set(namespace: 'kid1', remoteId: 'kid1', kids: true);
    expect(store.folders(), isEmpty);
    await store.create('Cartoons');
    expect(names(), ['Cartoons']);
    ProfileScope.reset();
    expect(names(), ['Mine']);
    expect(ProfileScope.profileBoxes, contains(AppConstants.listFoldersBox));
  });

  group('a title', () {
    late MyListRepositoryImpl list;
    late PrivateListService private;

    setUp(() {
      private = PrivateListService();
      list = MyListRepositoryImpl(
        _Unused(),
        MyListLocalDataSource(),
        _SignedOut(),
        folders: ListFolderSync(
          remote: _Unused(),
          store: store,
          account: () => null,
        ),
      );
    });

    test('off My List is out of its folders', () async {
      await list.addFavorite(_title);
      await store.create('One', withItem: _a);
      final two = await store.create('Two', withItem: _a);
      await store.put(two!.id, _b);
      await list.removeFavorite(_a.contentUrl);
      expect(
        [for (final f in store.folders()) f.items.toList()],
        [
          <FolderItem>[],
          [_b],
        ],
      );
    });

    test('made private is out of them under every address', () async {
      await list.addFavorite(_title);
      await store.create('One', withItem: _a);
      await store.create(
        'Two',
        withItem: (provider: 'src', contentUrl: _alias),
      );
      await PrivateMover(
        private: private,
        addFavorite: AddFavoriteUseCase(list),
        removeFavorite: RemoveFavoriteUseCase(list),
        history: HistoryService(),
        follows: _NoFollows(),
        lists: _NoLists(),
      ).moveIn(_title, {_a.contentUrl, _alias});
      expect(store.folders().expand((f) => f.items), isEmpty);
      expect(
        Hive.box(AppConstants.listFoldersBox).values.join(),
        isNot(anyOf(contains(_a.contentUrl), contains(_alias))),
      );
    });

    test('moved to another address takes its folders along', () async {
      const there = FavoriteEntity(
        provider: 'other',
        contentUrl: _alias,
        title: 'Frieren',
        thumbnail: 'p',
      );
      await list.addFavorite(_title);
      await store.create('One', withItem: _a);
      await list.moveFavorite(_a.contentUrl, there);
      expect(only().items, [(provider: 'other', contentUrl: _alias)]);
    });

    test('moved onto one already in the folder is there once', () async {
      final folder = await store.create('One', withItem: _a);
      await store.put(folder!.id, _b);
      await store.moveTitle(_a.contentUrl, _b);
      expect(only().items, [_b]);
    });
  });

  group('the account', () {
    ListFolder theirs(
      String id,
      String name, {
      int at = 5000,
      List<FolderItem> items = const [],
      int? deletedAt,
    }) => ListFolder(
      id: id,
      name: name,
      items: items,
      createdAt: 1,
      updatedAt: at,
      deletedAt: deletedAt,
    );

    test('brings its folders, and what it deleted goes', () async {
      final mine = await store.create('Anime');
      await settled();
      await store.adopt([
        theirs(mine!.id, '', deletedAt: 5000),
        theirs('server-1', 'Films', items: [_b]),
        theirs('server-2', '', deletedAt: 5000),
      ]);
      expect(names(), ['Films']);
      expect(store.pending(), isEmpty);
    });

    test('does not undo an edit made while it was answering', () async {
      final folder = await store.create('Anime');
      final sent = {folder!.id: folder.updatedAt};
      now = 2000;
      await store.rename(folder.id, 'Anime nights');
      await store.adopt([folder], sent: sent);
      expect(names(), ['Anime nights']);
      expect(store.pending(), hasLength(1));
    });

    test('knowing less loses nothing, and is told again', () async {
      await store.create('Anime', withItem: _a);
      await settled();
      expect(store.pending(), isEmpty);
      await store.adopt(const []);
      expect(only().items, [_a]);
      expect(store.pending().single.name, 'Anime');
    });

    test('puts two of one name together', () async {
      final folder = await store.create('Anime', withItem: _a);
      await store.adopt(
        [
          theirs('server-1', 'anime', items: [_b, _a]),
          theirs(folder!.id, '', deletedAt: 5000),
        ],
        sent: {folder.id: folder.updatedAt},
      );
      expect(only().id, 'server-1');
      expect(only().items, [_b, _a]);
    });

    test('an edit is newer than what it was made from', () async {
      await store.adopt([theirs('server-1', 'Films', at: 9000)]);
      now = 10;
      await store.put('server-1', _a);
      expect(only().updatedAt, 9001);
    });

    test('a title it cannot take stays on the device', () async {
      final long = (provider: 'ext', contentUrl: 'x' * 3000);
      final folder = await store.create('Anime', withItem: long);
      await store.adopt(
        [folder!.copyWith(items: const [])],
        sent: {folder.id: folder.updatedAt},
      );
      expect(only().items, [long]);
      expect(store.pending(), isEmpty);
    });

    test('keeps its own at sign-out', () async {
      await store.create('Anime');
      await store.clearLocalOnly();
      expect(store.folders(), isEmpty);
      expect(store.pending(), isEmpty);
    });
  });

  group('a backup', () {
    late Directory dir;
    setUp(
      () async => dir = await Directory.systemTemp.createTemp('sozo_folders_'),
    );
    tearDown(() => dir.delete(recursive: true));

    Future<File> file(Map<String, String> folders) async {
      final file = File('${dir.path}/backup.json');
      await file.writeAsString(
        jsonEncode({
          'format': BackupService.formatId,
          'version': 2,
          'boxes': {AppConstants.listFoldersBox: folders},
        }),
      );
      return file;
    }

    test('joins the folder of that name and leaves private ones out', () async {
      final folder = await store.create('Anime', withItem: _a);
      await store.put(folder!.id, _b);
      final saved = store.export();
      await store.clearLocalOnly();

      await PrivateListService().add(_title);
      await store.create('ANIME', withItem: (provider: 's', contentUrl: 'c'));
      final summary = await BackupService(
        folders: store,
      ).import(await file(saved));
      expect(summary.error, isNull);
      expect(only().name, 'ANIME');
      expect(only().items, [(provider: 's', contentUrl: 'c'), _b]);
    });

    test('brings a deleted folder back as a new one', () async {
      final folder = await store.create('Anime', withItem: _a);
      final saved = store.export();
      await store.delete(folder!.id);
      await BackupService(folders: store).import(await file(saved));
      expect(only().items, [_a]);
      expect(only().id, isNot(folder.id));
    });

    test('with nonsense in it changes nothing', () async {
      await BackupService(
        folders: store,
      ).import(await file({'a': 'not json', 'b': '{"id":"b"}', 'c': '[]'}));
      expect(store.folders(), isEmpty);
    });
  });
}
