import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/stremio/domain/stremio_error.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

void main() {
  group('what was pasted', () {
    const cases = {
      'https://a.example/manifest.json': 'https://a.example/manifest.json',
      '  https://a.example/manifest.json \n': 'https://a.example/manifest.json',
      '"https://a.example/manifest.json"': 'https://a.example/manifest.json',
      'https://a.example': 'https://a.example/manifest.json',
      'https://a.example/': 'https://a.example/manifest.json',
      'a.example': 'https://a.example/manifest.json',
      'https://a.example/configure': 'https://a.example/manifest.json',
      'stremio://a.example/manifest.json': 'https://a.example/manifest.json',
      'stremio://a.example/k3y=1/manifest.json':
          'https://a.example/k3y=1/manifest.json',
      'https://a.example/k3y=1/configure':
          'https://a.example/k3y=1/manifest.json',
      'https://a.example/manifest.json?t=1':
          'https://a.example/manifest.json?t=1',
      'https://web.stremio.com/#/addons?addon=https%3A%2F%2Fa.example%2Fmanifest.json':
          'https://a.example/manifest.json',
      'http://192.168.1.20:7000/manifest.json':
          'http://192.168.1.20:7000/manifest.json',
      '192.168.1.20:7000': 'http://192.168.1.20:7000/manifest.json',
      'stremio://127.0.0.1:7000/manifest.json':
          'http://127.0.0.1:7000/manifest.json',
      'http://localhost:7000': 'http://localhost:7000/manifest.json',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      test(key.trim(), () => expect(StremioUrls.manifestUrl(key), value));
    }

    StremioErrorKind? refused(String input) {
      try {
        StremioUrls.manifestUrl(input);
        return null;
      } on StremioException catch (e) {
        return e.kind;
      }
    }

    test('plain http is refused outside the home network', () {
      expect(
        refused('http://a.example/manifest.json'),
        StremioErrorKind.insecure,
      );
      expect(refused('http://8.8.8.8:80'), StremioErrorKind.insecure);
    });

    test('what is not a link', () {
      for (final t in ['', '  ', 'torrentio', 'two words', 'ftp://a.example']) {
        expect(refused(t), StremioErrorKind.invalidUrl, reason: '"$t"');
      }
    });
  });

  group('requests', () {
    const base = 'https://a.example/manifest.json';

    test('ids and arguments are escaped, one path part each', () {
      expect(
        '${StremioUrls.resource(base, 'stream', 'series', 'tt0108778:1:2')}',
        'https://a.example/stream/series/tt0108778%3A1%3A2.json',
      );
      expect(
        '${StremioUrls.resource(base, 'catalog', 'movie', 'top', {'search': 'Tom & Jerry/2', 'skip': '50'})}',
        'https://a.example/catalog/movie/top/search=Tom%20%26%20Jerry%2F2&skip=50.json',
      );
      expect(
        '${StremioUrls.resource(base, 'catalog', 'movie', 'top', {'genre': 'Sci-Fi'})}',
        'https://a.example/catalog/movie/top/genre=Sci-Fi.json',
      );
    });

    test('a configured address keeps its settings and its query', () {
      expect(
        '${StremioUrls.resource('https://a.example/k=1/manifest.json?t=9', 'meta', 'movie', 'tt1')}',
        'https://a.example/k=1/meta/movie/tt1.json?t=9',
      );
      expect(
        '${StremioUrls.configure('https://a.example/k=1/manifest.json')}',
        'https://a.example/k=1/configure',
      );
    });
  });

  group('private addresses', () {
    test('anything beyond the server is private', () {
      expect(StremioUrls.isPrivate('https://a.example/manifest.json'), isFalse);
      for (final u in [
        'https://a.example/abc/manifest.json',
        'https://a.example/manifest.json?key=1',
        'https://me:pw@a.example/manifest.json',
      ]) {
        expect(StremioUrls.isPrivate(u), isTrue, reason: u);
      }
    });

    test('a key is told from a folder name', () {
      expect(StremioUrls.looksSecret('public-catalog'), isFalse);
      expect(StremioUrls.looksSecret('stremio'), isFalse);
      expect(StremioUrls.looksSecret('a1b2c3d4e5'), isTrue);
      expect(StremioUrls.looksSecret('eyJhbGciOi'), isTrue);
      expect(StremioUrls.looksSecret('sort=size|key=1'), isTrue);
    });

    test('an addon id never repeats the key in its address', () {
      const url = 'https://a.example/s3cretkey9/manifest.json';
      expect(
        StremioUrls.addonId('org.x.s3cretkey9', url),
        isNot(contains('s3cretkey9')),
      );
      expect(StremioUrls.addonId('org.x', url), 'org.x');
      expect(StremioUrls.addonId('org x/y', url), 'org-x-y');
    });
  });

  group('ids', () {
    test('round trip', () {
      for (final ref in const [
        StremioRef('movie', 'tt0063350'),
        StremioRef('series', 'tt0108778', 'tt0108778:1:2'),
        StremioRef('channel', 'yt_id:UC/a%b', 'yt_id:UC/a%b:dQw4w9WgXcQ'),
        StremioRef('Фильм', 'x y?&#'),
      ]) {
        final again = StremioRef.parse(ref.encode())!;
        expect(
          (again.type, again.metaId, again.videoId),
          (ref.type, ref.metaId, ref.videoId),
        );
        expect(ref.encode(), isNot(contains(' ')));
      }
    });

    test('a film is its own video', () {
      expect(const StremioRef('movie', 'tt1').streamId, 'tt1');
      expect(const StremioRef('series', 'tt1', 'tt1:2:3').streamId, 'tt1:2:3');
    });

    test('anything else is refused', () {
      for (final t in ['', 'movie', 'movie/', '/tt1', 'a/b/c/d', 'a/%E0%']) {
        expect(StremioRef.parse(t), isNull, reason: t);
      }
    });
  });
}
