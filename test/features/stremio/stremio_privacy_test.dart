// A configured addon's address holds its owner's settings, often a key. It
// must not leave the device in a log, a backup or a synced row.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/diagnostics/player_log.dart';
import 'package:soplay/core/subtitles/subtitle_translation_service.dart';
import 'package:soplay/features/profile/data/extension_backup.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

import 'stremio_fakes.dart';

void main() {
  const secret = 'https://a.example/s3cretkey9/manifest.json';
  const open = 'https://b.example/manifest.json';

  tearDown(() => PlayerLog.privateParts = null);

  test('the log keeps neither the address nor the links it gave', () {
    PlayerLog.privateParts = () => StremioUrls.privateParts(secret);
    PlayerLog.hide('https://v.example/play/abcdef/film.mp4');
    final line = PlayerLog.redact(
      'GET https://a.example/s3cretkey9/stream/movie/tt1.json then '
      'https://v.example/play/abcdef/film.mp4 and https://w.example/x.mp4',
    );
    expect(line, isNot(contains('s3cretkey9')));
    expect(line, isNot(contains('abcdef')));
    expect(line, contains('v.example'));
    expect(line, contains('https://w.example/x.mp4'));
  });

  test('the translation server is not told a private subtitle address', () {
    const url = 'https://a.example/s3cretkey9/subs/1.srt';
    for (final provider in ['st:a', 'jf:srv1']) {
      final key = subtitleDocKey(provider, url);
      expect(key, isNot(contains('s3cretkey9')));
      expect(key, isNot(contains('a.example')));
      expect(key, subtitleDocKey(provider, url));
      expect(key, isNot(subtitleDocKey(provider, '$url?2')));
    }
    expect(subtitleDocKey('vidapi', url), url);
  });

  test('a backup carries open addresses and only names private ones', () async {
    final store = await storeWith([
      addonAt(secret, manifestJson(id: 'a', name: 'Mine')),
      addonAt(open, manifestJson(id: 'b', name: 'Open')),
    ]);
    final host = StremioHost(store: store, client: fakeClient(FakeAddons()));
    final data = await ExtensionBackup(hosts: [host]).export();
    expect('$data', isNot(contains('s3cretkey9')));
    expect(data['stremio'], {
      'repos': [open],
      'sources': {'a': 'Mine', 'b': 'Open'},
    });
  });

  test('restoring adds the open ones and names the rest', () async {
    final store = StremioAddonStore(box: () => null);
    final host = StremioHost(
      store: store,
      client: fakeClient(
        FakeAddons({
          'b.example/manifest.json': manifestJson(id: 'b', name: 'Open'),
        }),
      ),
    );
    final report = await ExtensionBackup(hosts: [host]).restore({
      'stremio': {
        'repos': [open, 'https://gone.example/manifest.json'],
        'sources': {'a': 'Mine', 'b': 'Open'},
      },
    });
    expect(store.addons().single.name, 'Open');
    expect(report.reposAdded, 1);
    expect(report.failedRepos, ['https://gone.example/manifest.json']);
    expect(report.missingSources, ['Mine']);
  });
}
