import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/stremio/data/stremio_streams.dart';

void main() {
  StremioStream parse(Map<String, dynamic> json) => StremioStream.parse(json)!;

  test('what each entry is', () {
    final hash = 'A' * 40;
    expect(
      parse({'url': 'https://v.example/a.mp4'}).kind,
      StremioStreamKind.direct,
    );
    expect(parse({'ytId': 'dQw4w9WgXcQ'}).kind, StremioStreamKind.youtube);
    final link = parse({
      'url': 'https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=3',
    });
    expect(
      (link.kind, link.target),
      (StremioStreamKind.youtube, 'dQw4w9WgXcQ'),
    );
    final torrent = parse({'infoHash': hash});
    expect(
      (torrent.kind, torrent.target),
      (StremioStreamKind.torrent, hash.toLowerCase()),
    );
    expect(
      parse({'externalUrl': 'https://shop.example/film'}).kind,
      StremioStreamKind.external,
    );
  });

  test('what cannot be opened is left out', () {
    for (final json in <Map<String, dynamic>>[
      {},
      {'url': 'rtmp://v.example/live'},
      {'infoHash': 'not a hash'},
      {'externalUrl': 'stremio:///detail/movie/tt1'},
      {'nzbUrl': 'https://v.example/a.nzb'},
      {'url': 7},
    ]) {
      expect(StremioStream.parse(json), isNull, reason: '$json');
    }
  });

  test('headers, size, quality and file name reach the row', () {
    final s = parse({
      'name': 'Films\n1080p',
      'title': 'The.Film.1080p.x265.mkv\n💾 1.5 GB ⚙️ Cinema',
      'url': 'https://v.example/play/1',
      'behaviorHints': {
        'notWebReady': true,
        'proxyHeaders': {
          'request': {'Referer': 'https://v.example/', 'X-N': 1},
        },
      },
    });
    final row = s.toSource('Films', url: s.target, type: s.container);
    expect(row['headers'], {'Referer': 'https://v.example/', 'X-N': '1'});
    expect(row['height'], 1080);
    expect(row['codec'], 'h265');
    expect(row['type'], 'mkv');
    expect(row['sizeBytes'], (1.5 * 1024 * 1024 * 1024).round());
    expect(row['quality'], 'Films · 1080p');
  });

  test('the size and name the addon states win over its text', () {
    final s = parse({
      'title': 'about 2 GB',
      'url': 'https://v.example/x',
      'behaviorHints': {'videoSize': 1000, 'filename': 'a.mp4'},
    });
    expect((s.sizeBytes, s.container), (1000, 'mp4'));
  });

  test('container by address and by name', () {
    String? of(String url, [String title = '']) =>
        parse({'url': url, 'title': title}).container;
    expect(of('https://v.example/a.m3u8?x=1'), 'hls');
    expect(of('https://v.example/a.mpd'), 'dash');
    expect(of('https://v.example/a.webm'), 'mkv');
    expect(of('https://v.example/a', 'Film 1080p MKV'), 'mkv');
    expect(of('https://v.example/a'), isNull);
  });

  test('the server is what is left of the name', () {
    String hint(String name) =>
        parse({'name': name, 'url': 'https://v.example/a'}).serverHint('Films');
    expect(hint('Films | 1080p'), '');
    expect(hint('Films • Alpha 720p HDR'), 'Alpha');
    expect(hint('Beta'), 'Beta');
  });

  test('a magnet carries the file name and the trackers', () {
    final s = parse({
      'infoHash': 'b' * 40,
      'sources': ['tracker:udp://t.example:80', 'dht:xyz'],
      'behaviorHints': {'filename': 'Show S01E02 & more.mkv'},
    });
    final uri = Uri.parse(s.magnet);
    expect(uri.queryParametersAll['tr'], ['udp://t.example:80']);
    expect(uri.queryParameters['dn'], 'Show S01E02 & more.mkv');
    expect(uri.queryParameters['xt'], 'urn:btih:${'b' * 40}');
  });

  test('subtitles: named by language, a few each, no repeats', () {
    final list = stremioSubtitles([
      for (var i = 0; i < 7; i++)
        {'lang': 'eng', 'url': 'https://s.example/$i.srt'},
      {'lang': 'eng', 'url': 'https://s.example/0.srt'},
      {'lang': 'uzb', 'url': 'https://s.example/uz.srt'},
      {'lang': 'rus', 'url': 'ftp://s.example/ru.srt'},
      {'url': 'https://s.example/none.srt'},
    ]);
    expect(list, hasLength(6));
    expect(list.first, {'label': 'English', 'file': 'https://s.example/0.srt'});
    expect(list[1]['label'], 'English · 2');
    expect(list.last['file'], 'https://s.example/uz.srt');
  });
}
