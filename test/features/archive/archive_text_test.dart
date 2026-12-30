import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';
import 'package:soplay/features/archive/domain/archive_text.dart';

void main() {
  group('titles', () {
    const cleaned = {
      'The General (complete & clearer) (1926)': 'The General',
      'His Girl Friday (1940) 720p': 'His Girl Friday',
      'Nosferatu [Restored]': 'Nosferatu',
      'Nosferatu_DVD_quality': 'Nosferatu',
      'Charlie Chaplin\'s " The Pawnshop"': 'Charlie Chaplin\'s "The Pawnshop"',
      'Lost World, The': 'The Lost World',
      'Island of Yesterday: Sumatra, Dutch West Indies, The':
          'The Island of Yesterday: Sumatra, Dutch West Indies',
    };
    for (final e in cleaned.entries) {
      test(e.key, () => expect(ArchiveText.title(e.key), e.value));
    }

    test('real titles stay as they are', () {
      for (final t in [
        '20,000 Leagues Under the Sea',
        'One A.M.',
        'D.O.A.',
        '1941',
        'News Parade of 1945',
        'M',
        'Plan 9 from Outer Space',
        'Steamboat Bill, Jr.',
        'Das Kabinett des Doktor Caligari',
        'Battleship Potemkin (Броненосец Потёмкин)',
      ]) {
        expect(ArchiveText.title(t), t);
      }
    });

    test('an upload with no title goes by its identifier', () {
      final item = ArchiveItem({'identifier': 'CC_1916_TheRink'});
      expect(item.title, 'CC_1916_TheRink');
    });
  });

  test('a description loses its HTML and keeps its lines', () {
    expect(
      ArchiveText.plain(
        '<div>Directed by <b>Fritz&nbsp;Lang</b> &amp; friends.<br />'
        'Second line<script>alert(1)</script></div>',
      ),
      'Directed by Fritz Lang & friends.\nSecond line',
    );
  });

  test('chapters sort the way people count', () {
    final names = ['ch10.mp4', 'ch2.mp4', 'ch1.mp4']
      ..sort(ArchiveText.naturalCompare);
    expect(names, ['ch1.mp4', 'ch2.mp4', 'ch10.mp4']);
  });

  group('odd metadata', () {
    test('a field can be a number, a list or missing', () {
      expect(ArchiveItem({'year': 1926}).year, 1926);
      expect(
        ArchiveItem({
          'year': ['1926', '1927'],
        }).year,
        1926,
      );
      expect(ArchiveItem({'date': '1919-01-01T00:00:00Z'}).year, 1919);
      expect(ArchiveItem({'title': 'Haxan (1922)'}).year, 1922);
      expect(ArchiveItem({'year': 'unknown'}).year, isNull);
      expect(ArchiveItem(const {}).year, isNull);
    });

    test('subjects come as a list or in one line', () {
      final list = ArchiveItem({
        'subject': ['Comedy', 'comedy', 'Romance'],
      });
      final line = ArchiveItem({'subject': 'Comedy; Romance'});
      expect(list.genres.map((g) => g.toLowerCase()), ['comedy', 'romance']);
      expect(line.genres.map((g) => g.toLowerCase()), ['comedy', 'romance']);
      expect(ArchiveItem(const {}).genres, isEmpty);
    });

    test('words that say nothing about the film are not genres', () {
      final item = ArchiveItem({
        'title': 'Detour',
        'subject': ['Film-Noir', 'pdmovies', 'Public Domain', 'detour', 'film'],
      });
      expect(item.genres, ['Film-Noir']);
    });

    test('a company that paid for a film did not direct it', () {
      ArchiveItem by(String collection) => ArchiveItem({
        'creator': 'Castle Films',
        'collection': [collection],
      });
      expect(by('prelinger').maker, isNull);
      expect(by('feature_films').maker, 'Castle Films');
    });

    test('running time is written in many ways', () {
      Duration? of(String? s) => ArchiveItem.durationFrom(s);
      expect(of('1:18:44'), const Duration(hours: 1, minutes: 18, seconds: 44));
      expect(of('22:01'), const Duration(minutes: 22, seconds: 1));
      expect(of('4891.26')?.inSeconds, 4891);
      expect(of(null), isNull);
      expect(of('unknown'), isNull);
    });
  });

  test('only addresses of the Archive name an item', () {
    String? of(String s) => ArchiveItem.identifierOf(s);
    expect(of('https://archive.org/details/Sintel'), 'Sintel');
    expect(of('https://www.archive.org/download/Sintel/a.mp4'), 'Sintel');
    expect(of('Sintel'), 'Sintel');
    expect(of('https://archive.org.evil.example/details/Sintel'), isNull);
    expect(of('https://example.com/details/Sintel'), isNull);
    expect(of('https://archive.org/search?query=x'), isNull);
    expect(of('../../etc/passwd'), isNull);
  });
}
