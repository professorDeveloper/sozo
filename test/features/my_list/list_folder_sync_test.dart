// Folders and the account: what goes up, and that an account which cannot
// take them is nobody's trouble.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folders_remote_data_source.dart';
import 'package:soplay/features/my_list/data/list_folder_sync.dart';

const _a = (provider: 'src', contentUrl: 'https://a.test/1');

/// The server as the contract has it, or as [status] says.
class _Server implements HttpClientAdapter {
  final folders = <String, Map<String, dynamic>>{};
  final calls = <String>[];
  int status = 200;
  Map<String, dynamic> error = {'message': 'Not found'};
  Completer<void>? hold;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add('${options.method} ${options.path}');
    await hold?.future;
    if (status == 200 && options.method == 'PUT') {
      for (final folder in (options.data as Map)['folders'] as List) {
        final row = jsonDecode(jsonEncode(folder)) as Map<String, dynamic>;
        final known = folders[row['id']];
        if (known != null &&
            '${row['updatedAt']}'.compareTo('${known['updatedAt']}') <= 0) {
          continue;
        }
        if (known == null && row['deletedAt'] != null) continue;
        folders['${row['id']}'] = row;
      }
    }
    return ResponseBody.fromString(
      jsonEncode(
        status == 200
            ? {
                'folders': [...folders.values],
              }
            : error,
      ),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Server server;
  late ListFolderStore store;
  late StreamController<void> network;
  String? account;

  ListFolderSync start() => ListFolderSync(
    remote: ListFoldersRemoteDataSource(
      dio: Dio(BaseOptions(baseUrl: 'https://api.test'))
        ..httpClientAdapter = server,
    ),
    store: store,
    account: () => account,
    reconnects: network.stream,
  );

  setUp(() async {
    ProfileScope.reset();
    account = 'me';
    server = _Server();
    network = StreamController<void>.broadcast();
    for (final box in [
      AppConstants.listFoldersBox,
      ProfileScope.boxFor(AppConstants.listFoldersBox, 'kid1'),
    ]) {
      await Hive.openBox(box, bytes: Uint8List(0));
    }
    store = ListFolderStore();
  });

  tearDown(() async {
    ProfileScope.reset();
    await network.close();
    await Hive.close();
  });

  test('what was made signed out goes up with the first sync', () async {
    account = null;
    final sync = start();
    await store.create('Anime', withItem: _a);
    await sync.sync();
    expect(server.calls, isEmpty);

    account = 'me';
    await sync.sync();
    expect(server.calls, ['PUT /auth/list-folders']);
    expect(server.folders.values.single['items'], [
      {'provider': 'src', 'contentUrl': 'https://a.test/1'},
    ]);
    expect(store.pending(), isEmpty);
  });

  test('every edit goes up, a deletion too', () async {
    final sync = start();
    final folder = await store.create('Anime');
    await sync.sync();
    await store.rename(folder!.id, 'Films');
    await sync.sync();
    expect(server.folders[folder.id]!['name'], 'Films');
    await store.delete(folder.id);
    await sync.sync();
    expect(server.folders[folder.id]!['deletedAt'], isNotNull);
    expect(store.folders(), isEmpty);
    expect(Hive.box(AppConstants.listFoldersBox).isEmpty, isTrue);
  });

  test('a server without folders is asked once in a run', () async {
    server.status = 404;
    final sync = start();
    await sync.sync();
    await store.create('Anime', withItem: _a);
    await sync.sync();
    network.add(null);
    await pumpEventQueue();
    expect(server.calls, hasLength(1));
    expect(store.folders().single.items, [_a]);

    server.status = 200;
    await start().sync();
    expect(server.folders, hasLength(1));
  });

  test('a profile the account no longer has is not such a server', () async {
    server
      ..status = 404
      ..error = {'code': 'PROFILE_NOT_FOUND'};
    final sync = start();
    await sync.sync();
    await sync.sync();
    expect(server.calls, hasLength(2));
  });

  test('a failure waits for the network, and says nothing', () async {
    server.status = 500;
    start();
    await store.create('Anime');
    await pumpEventQueue();
    expect(store.pending(), hasLength(1));
    server.status = 200;
    network.add(null);
    await pumpEventQueue();
    expect(server.folders, hasLength(1));
    expect(store.pending(), isEmpty);
  });

  test('an answer for another profile is not taken', () async {
    server.folders['theirs-1'] = {
      'id': 'theirs-1',
      'name': 'Mine',
      'items': <Object>[],
      'createdAt': '2026-12-01T00:00:00.000Z',
      'updatedAt': '2026-12-01T00:00:00.000Z',
    };
    server.hold = Completer<void>();
    final running = start().sync();
    await pumpEventQueue();
    ProfileScope.set(namespace: 'kid1', remoteId: 'kid1', kids: true);
    server.hold!.complete();
    await running;
    expect(store.folders(), isEmpty);
    ProfileScope.reset();
    expect(store.folders(), isEmpty);
  });

  test('a folder the account has no room for is not sent for ever', () async {
    final sync = start();
    server.status = 200;
    await store.create('Anime');
    await sync.sync();
    server.folders.clear();
    server.calls.clear();
    await sync.sync().timeout(const Duration(seconds: 5));
    expect(store.folders(), hasLength(1));
    expect(server.calls.length, lessThan(4));
  });
}
