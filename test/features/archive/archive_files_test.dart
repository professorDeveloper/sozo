import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/domain/archive_files.dart';

import 'archive_fakes.dart';

Map<String, dynamic> _file(
  String name, {
  num? length,
  String format = 'h.264',
  int size = 100000000,
  int height = 480,
  String? title,
}) => {
  'name': name,
  'format': format,
  'size': '$size',
  'height': '$height',
  'length': ?length?.toString(),
  'title': ?title,
};

List<ArchivePart> _parts(List<Map<String, dynamic>> files) =>
    ArchiveFiles.parts(ArchiveFiles.parse(files));

void main() {
  test('one film in several encodings is one film with a quality choice', () {
    final part = ArchiveFiles.parts(filesOf(fixture('qualities'))).single;
    expect(part.qualities.map((f) => f.lines), [1080, 720, 480, 360, 240, 144]);
    expect(part.qualities.first.name, 'Sita_Sings_the_Blues_1080p.mp4');
    expect(part.preferred.lines, 720, reason: '1080p is 7 megabits a second');
  });

  test('the pieces of a DVD give way to the whole film', () {
    final part = ArchiveFiles.parts(filesOf(fixture('disc'))).single;
    expect(part.qualities.single.name, 'Night.mp4');
  });

  test('a raw MPEG-2 and an old Real file are never the answer', () {
    final part = ArchiveFiles.parts(filesOf(fixture('prelinger'))).single;
    expect(part.preferred.name, 'PrivateL1947.mp4');
    expect(part.qualities.map((f) => f.extension).toSet(), {'mp4'});
    expect(
      part.qualities.map((f) => f.name),
      isNot(contains('PrivateL1947_edit.mp4')),
    );
  });

  test('the chapters of a serial come in order', () {
    final parts = ArchiveFiles.parts(filesOf(fixture('serial')));
    expect(parts.map((p) => p.preferred.name), [
      for (var i = 1; i <= 7; i++) 'Tih-Minh.0$i.mp4',
    ]);
    expect(ArchiveFiles.names(parts, item: 'Tih-Minh'), everyElement(isNull));
  });

  test('a chapter with a name keeps it', () {
    final parts = ArchiveFiles.parts(filesOf(fixture('titled_chapters')));
    expect(
      ArchiveFiles.names(parts, item: 'Rin Tin Tin THE LONE DEFENDER'),
      containsAllInOrder([
        'The Mystery of the Desert',
        'The Fugitive',
        'Jaws of Peril',
      ]),
    );
  });

  test('chapter 10 comes after chapter 2', () {
    final parts = _parts([
      for (final n in [10, 2, 1]) _file('Serial chapter $n.mp4', length: 1200),
    ]);
    expect(parts.map((p) => p.preferred.name), [
      'Serial chapter 1.mp4',
      'Serial chapter 2.mp4',
      'Serial chapter 10.mp4',
    ]);
  });

  test('parts of the same length are parts, not copies', () {
    final parts = _parts([
      _file('film_part1.mp4', length: 2700),
      _file('film_part2.mp4', length: 2700),
    ]);
    expect(parts, hasLength(2));
  });

  test('chapters of the same length are not copies either', () {
    final parts = _parts([
      _file('Chapter01-Murder.mp4', length: 1116),
      _file('Chapter02-Treachery.mp4', length: 1115),
      _file('Chapter03-Rides.mp4', length: 1065),
    ]);
    expect(parts, hasLength(3));
    expect(
      _parts([
        _file('Chapter01-Murder.mp4', length: 1116),
        _file('Chapter02-Treachery.mp4', length: 1115),
      ]),
      hasLength(2),
    );
  });

  test('two prints of one film are one film, the sharper', () {
    final film = _parts([
      _file('secret_weapon_ipod.mp4', length: 4113, height: 240),
      _file('holmes_and_the_secret_weapon.mp4', length: 4071),
    ]).single;
    expect(
      film.qualities.map((f) => f.name),
      ['holmes_and_the_secret_weapon.mp4'],
      reason: 'the other runs differently, so it is no quality of this one',
    );
    expect(
      _parts([
        _file('hometown_story.mp4', length: 3830),
        _file('hometownstory.mp4', length: 3658),
      ]),
      hasLength(1),
    );
  });

  test('two long parts of a film stay two', () {
    for (final (a, b) in [
      ('nibelungen.mp4', 'nibelungen_part_two.mp4'),
      ('siegfried.mp4', 'kriemhilds_revenge.mp4'),
    ]) {
      final parts = _parts([_file(a, length: 5400), _file(b, length: 5500)]);
      expect(parts, hasLength(2), reason: '$a, $b');
    }
  });

  test('a bit rate in the name is no part', () {
    final film = _parts([
      _file('128/fair_128.mp4', length: 3283, height: 180),
      _file('256/fair_256.mp4', length: 3283, height: 240),
      _file('ipod/fair_ipod.mp4', length: 3283),
    ]).single;
    expect(film.qualities.map((f) => f.lines), [480, 240, 144]);
  });

  test('an encoding that broke off is not a quality', () {
    final film = _parts([
      _file('pied.mp4', length: 5220),
      _file('pied_512kb.mp4', length: 1392, height: 240),
    ]).single;
    expect(film.qualities.single.name, 'pied.mp4');
  });

  test('samples, trailers and thumbnails are skipped', () {
    final parts = _parts([
      _file('Film.mp4', length: 5400),
      _file('Film_trailer.mp4', length: 120),
      _file('Film.sample.mp4', length: 60),
      _file('Film.thumbs/Film_0001.jpg', format: 'Thumbnail'),
    ]);
    expect(parts.single.preferred.name, 'Film.mp4');
  });

  test('a trailer is played when it is all there is', () {
    expect(_parts([_file('Film_trailer.mp4', length: 120)]), hasLength(1));
  });

  test('an item without an MP4 has nothing to play', () {
    expect(_parts([_file('Film.mpeg', format: 'MPEG2')]), isEmpty);
    expect(ArchiveFiles.parts(ArchiveFiles.parse(null)), isEmpty);
  });

  test('private files are not offered', () {
    final files = ArchiveFiles.parse([
      {..._file('Film.mp4'), 'private': 'true'},
    ]);
    expect(files, isEmpty);
  });

  test('subtitle files know their language', () {
    final files = filesOf(fixture('subtitles'));
    final part = ArchiveFiles.parts(files).single;
    final subtitles = ArchiveFiles.subtitles(files, part, only: true);
    expect(subtitles.map((s) => s.language).toSet(), {'en', 'es', 'fr', 'it'});
    expect(subtitles.every((s) => !s.automatic), isTrue);
  });

  test('subtitles made by a machine are told apart', () {
    final files = ArchiveFiles.parse([
      _file('Newsreel_512kb.mp4', length: 180),
      for (final n in [
        'Newsreel_512kb.autogenerated.srt',
        'Newsreel_512kb.asr.srt',
      ])
        {'name': n, 'format': 'SubRip', 'size': '900'},
    ]);
    final part = ArchiveFiles.parts(files).single;
    final subtitles = ArchiveFiles.subtitles(files, part, only: true);
    expect(subtitles.single.automatic, isTrue);
  });

  test('each chapter gets its own subtitles', () {
    final files = filesOf(fixture('titled_chapters'));
    final parts = ArchiveFiles.parts(files);
    final second = ArchiveFiles.subtitles(files, parts[1], only: false);
    expect(second.single.file.name, 'RTTLD02.asr.srt');
    expect(second.single.automatic, isTrue);
  });
}
