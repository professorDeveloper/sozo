import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/features/tonight/domain/tonight_candidate.dart';
import 'package:soplay/features/tonight/domain/tonight_mood.dart';

import 'tonight_support.dart';

void main() {
  late TonightWorld world;

  setUp(() async => world = await TonightWorld.open());
  tearDown(TonightWorld.close);

  test('the answers and the titles passed are remembered', () async {
    final store = world.store;
    expect(store.mood, isNull);
    await store.setMood(TonightMood.scary);
    await store.setKind(TonightKind.series);
    await store.pass('heat');

    expect(store.mood, TonightMood.scary);
    expect(store.kind, TonightKind.series);
    expect(store.passed, {'heat': world.now});

    await store.setMood(null);
    expect(store.mood, isNull);
    expect(store.kind, TonightKind.series);
  });

  test('a title that has rested is dropped from the box', () async {
    await world.store.pass('old');
    world.now = world.now.add(const Duration(days: 6));
    await world.store.pass('new');
    expect(world.store.passed.keys, ['new']);
  });

  test('starting over brings back this evening only', () async {
    await world.store.pass('last night');
    world.now = world.now.add(const Duration(days: 1));
    await world.store.pass('tonight');
    await world.store.forgetTonight();
    expect(world.store.passed.keys, ['last night']);
  });

  test('each profile has its own', () async {
    await world.store.setMood(TonightMood.funny);
    await world.store.pass('heat');
    ProfileScope.set(namespace: 'kid');
    expect(world.store.mood, isNull);
    expect(world.store.passed, isEmpty);
    await world.store.setMood(TonightMood.family);
    ProfileScope.reset();
    expect(world.store.mood, TonightMood.funny);
  });

  test('incognito writes nothing and still does not repeat itself', () async {
    await world.store.pass('before');
    final written = '${Hive.box(AppConstants.settingsBox).toMap()}';
    world.hive.incognito = true;
    await world.store.pass('heat');
    await world.store.setMood(TonightMood.funny);

    expect(world.store.passed.keys, containsAll(['before', 'heat']));
    expect(world.store.mood, TonightMood.funny);
    expect('${Hive.box(AppConstants.settingsBox).toMap()}', written);

    world.hive.incognito = false;
    expect(world.store.passed.keys, ['before']);
    expect(world.store.mood, isNull);
  });
}
