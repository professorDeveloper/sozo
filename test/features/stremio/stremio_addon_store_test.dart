import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';

import 'stremio_fakes.dart';

void main() {
  StremioManifest manifest(String id, {String? name}) =>
      StremioManifest.parse(manifestJson(id: id, name: name ?? id));

  Future<StremioAddonStore> three() async {
    final store = StremioAddonStore(box: () => null);
    for (final id in ['a', 'b', 'c']) {
      await store.add('https://$id.example/manifest.json', manifest(id));
    }
    return store;
  }

  List<String> ids(StremioAddonStore s) => [for (final a in s.addons()) a.id];

  test('keeps the order it is given', () async {
    final store = await three();
    await store.move(2, 0);
    expect(ids(store), ['c', 'a', 'b']);
    await store.move(0, 1);
    expect(ids(store), ['a', 'c', 'b']);
    await store.move(5, 0);
    expect(ids(store), ['a', 'c', 'b']);
  });

  test('off, on and removed', () async {
    final store = await three();
    var changes = 0;
    store.revision.addListener(() => changes++);
    await store.setEnabled('b', false);
    expect([for (final a in store.enabled()) a.id], ['a', 'c']);
    expect(store.byId('st:b')!.enabled, isFalse);
    await store.remove('a');
    expect(ids(store), ['b', 'c']);
    expect(store.byId('a'), isNull);
    expect(changes, 2);
  });

  test(
    'a new address for an addon already here replaces the old one',
    () async {
      final store = await three();
      await store.setEnabled('b', false);
      final again = await store.add(
        'https://b.example/k3y/manifest.json',
        manifest('b', name: 'B two'),
      );
      expect(again.id, 'b');
      expect(ids(store), ['a', 'b', 'c']);
      final b = store.byId('b')!;
      expect(b.manifestUrl, 'https://b.example/k3y/manifest.json');
      expect(b.name, 'B two');
      expect(b.enabled, isFalse);
    },
  );

  test('is read back from the box', () async {
    final dir = await Directory.systemTemp.createTemp('stremio_store');
    Hive.init(dir.path);
    final box = await Hive.openBox<dynamic>(StremioAddonStore.boxName);
    addTearDown(() async {
      await Hive.close();
      await dir.delete(recursive: true);
    });
    await StremioAddonStore().add(
      'https://a.example/manifest.json',
      manifest('a'),
    );
    expect(StremioAddonStore().addons().single.name, 'a');

    await box.put('addons', '{broken');
    expect(StremioAddonStore().addons(), isEmpty);
  });
}
