// Whoever signs in next on this device must find nothing of the person before,
// and must not take it over to their own account.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/core/storage/profile_storage.dart';
import 'package:soplay/features/auth/data/datasources/auth_remote_data_source.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/auth/data/repositories/auth_repository_impl.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';
import 'package:soplay/features/profiles/data/profiles_remote_data_source.dart';
import 'package:soplay/features/search/data/search_recents_store.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/follow_sync_remote_data_source.dart';
import 'package:soplay/features/tracker/data/follow_sync_service.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';

class _Nothing
    implements
        AuthRemoteDataSource,
        ProfilesRemoteDataSource,
        GetEpisodesUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoPush implements NotificationService {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Follows implements FollowSyncRemoteDataSource {
  List<FollowedTitle>? uploaded;

  @override
  Future<List<FollowedTitle>> sync({
    required List<FollowedTitle> items,
    required List<({String provider, String contentUrl, int at})> deleted,
  }) async => uploaded = items;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Box settings;
  late HiveService hive;
  late AuthRepositoryImpl auth;
  var announced = 0;

  Future<void> signIn(String id) => hive.saveAuth(
    accessToken: 'a',
    refreshToken: 'r',
    user: UserModel(id: id, email: ''),
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('sozo_sign_out_');
    Hive.init(dir.path);
    ProfileStorage.directory = dir.path;
    ProfileScope.reset();
    settings = await Hive.openBox(AppConstants.settingsBox);
    await Hive.openBox(AppConstants.authBox);
    for (final name in ProfileScope.profileBoxes) {
      await Hive.openBox(name);
    }
    await getIt.reset();
    hive = HiveService();
    getIt.registerSingleton<HiveService>(hive);
    announced = 0;
    getIt.registerSingleton<ProfileSession>(
      ProfileSession(
        remote: _Nothing(),
        isLoggedIn: () => hive.isLoggedIn,
        onScopeChanged: ({required bool resync}) async {
          expect(resync, isFalse);
          announced++;
        },
      ),
    );
    auth = AuthRepositoryImpl(_Nothing(), hive);
    await signIn('first');
  });

  tearDown(() async {
    ProfileScope.reset();
    await getIt.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('no setting of the person who left stays', () async {
    for (final key in ProfileScope.profileKeys) {
      await settings.put(key, 'theirs');
    }
    await hive.pushLiveTvRecent('news');
    await hive.setLiveTvFavourites(['news']);
    await hive.setLiveTvScope('country:IN');
    await hive.setCatalogueLink('tmdb:1', 'src');
    await settings.put(AppConstants.languageKey, 'uz');

    await auth.clearLocalSession();

    expect(settings.keys, [AppConstants.languageKey]);
    expect(announced, 2, reason: 'open pages are told after the wipe too');
  });

  test('the next account gets none of their follows or searches', () async {
    final remote = _Follows();
    final follows = FollowService(
      hive: hive,
      getEpisodes: _Nothing(),
      notifications: _NoPush(),
    );
    await follows.follow(
      const FollowedTitle(
        contentUrl: 'https://src.test/a',
        provider: 'src',
        title: 'A Title',
        thumbnail: '',
        lastEpisodeCount: 1,
        addedAt: 1,
      ),
    );
    await SearchRecentsStore().add('a title');

    await auth.clearLocalSession();
    await signIn('second');
    final sync = FollowSyncService(
      remote: remote,
      follows: follows,
      isSignedIn: () => hive.isLoggedIn,
    );
    await sync.fullSync(force: true);

    expect(remote.uploaded, isEmpty);
    expect(SearchRecentsStore().load(), isEmpty);
  });

  test('18+ is off again, also where an old switch had it on', () async {
    await settings.put(AppConstants.showNsfwMangaSourcesKey, true);
    await hive.setShowAdultContent(false);
    await auth.clearLocalSession();
    expect(hive.showAdultContent, isFalse);
  });

  // It is on this device only, and behind the device's PIN.
  test('the private list is not thrown away', () async {
    await PrivateListService().add(
      const FavoriteEntity(
        provider: 'p',
        contentUrl: 'x',
        title: 'X',
        thumbnail: '',
      ),
    );
    await auth.clearLocalSession();
    expect(PrivateListService().getAll(), hasLength(1));
  });
}
