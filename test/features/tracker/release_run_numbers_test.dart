// A push names an episode by the source's own number; the feed, the card and
// the episode list go by its place in the whole run.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/notifications/data/release_notifier.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/notifications/presentation/notification_routing.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/follow_sync_service.dart';
import 'package:soplay/features/tracker/data/release_feed_store.dart';
import 'package:soplay/features/tracker/data/release_inbox.dart';
import 'package:soplay/features/tracker/data/release_watch.dart';
import 'package:soplay/features/tracker/domain/entities/followed_title.dart';

class _Hive implements HiveService {
  List<Map<String, dynamic>> raw = [];
  @override
  List<Map<String, dynamic>> getFollowedRaw() => [
    for (final e in raw) {...e},
  ];
  @override
  Future<void> setFollowedRaw(List<Map<String, dynamic>> items) async =>
      raw = items;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Episodes implements GetEpisodesUseCase {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Notifications implements NotificationService {
  final shown = <ReleaseAlert>[];
  @override
  Future<void> showRelease(ReleaseAlert alert) async => shown.add(alert);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sync implements FollowSyncService {
  @override
  final revision = ValueNotifier<int>(0);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late FollowService follows;
  late ReleaseFeedStore feed;
  late ReleaseWatch watch;
  late _Notifications notifications;

  setUp(() async {
    ProfileScope.reset();
    // Seasons of 7, 13, 13, 13 and 13 episodes.
    final hive = _Hive()
      ..raw = [
        const FollowedTitle(
          contentUrl: 'u',
          provider: 'p1',
          title: 'T',
          thumbnail: '',
          lastEpisodeCount: 59,
          sourceCount: 13,
        ).toJson(),
      ];
    notifications = _Notifications();
    follows = FollowService(
      hive: hive,
      getEpisodes: _Episodes(),
      notifications: notifications,
    );
    feed = ReleaseFeedStore(
      box: await Hive.openBox('run_numbers', bytes: Uint8List(0)),
    );
    watch = ReleaseWatch(
      follows: follows,
      sync: _Sync(),
      feed: feed,
      notifications: notifications,
      isSignedIn: () => true,
      intervalHours: () => 6,
      adult: () => false,
      inbox: () async => ReleaseInbox(Directory('unused')),
    );
    getIt.registerSingleton<FollowService>(follows);
  });

  tearDown(() async {
    await getIt.reset();
    await Hive.close();
  });

  const push = ReleaseAlert(
    provider: 'p1',
    contentUrl: 'u',
    title: 'T',
    episodeNumber: 14,
  );

  test('a push is one new episode, at its place in the run', () async {
    await watch.recordPush(push);
    final entry = feed.entries().single;
    expect((entry.fromEpisode, entry.episode), (60, 60));
    expect(entry.newCount, 1);

    await watch.recordPush(push);
    expect(feed.entries().single.newCount, 1);
  });

  test('its tap opens on that episode, before and after the count', () async {
    int? opened(Map<String, dynamic> data) =>
        inAppNumbers(data)['episodeNumber'] as int?;
    expect(opened(push.toPayload()), 60);
    await watch.recordPush(push);
    expect(opened(push.toPayload()), 60);
    expect(opened({...push.toPayload(), 'episodeNumber': '14'}), 60);
  });

  test("the app's own notification is in its numbers already", () async {
    await watch.recordGrowth((
      title: follows.get('u')!,
      fromEpisode: 60,
      episode: 61,
      label: null,
      announce: true,
    ));
    final data = notifications.shown.single.toPayload();
    expect(inAppNumbers(data)['episodeNumber'], 60);
  });
}
