import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/data/models/episode_model.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/manga/domain/reading/chapter_number.dart';

EpisodeEntity ch(int place, String label, {double? number, String? group}) =>
    EpisodeEntity(
      episode: place,
      label: label,
      mediaRef: '$place',
      sourceNumber: number,
      scanlator: group,
    );

void main() {
  group('the number a name gives', () {
    const names = <String, double?>{
      'Chapter 34': 34,
      'Ch. 034': 34,
      'Vol. 3 Ch. 34.5 - The Gate': 34.5,
      'Vol.01 Chapter 7: 2 Wolves': 7,
      'Chapter 34v2': 34,
      'Chapter 34-2': 34.2,
      '34 - The Gate': 34,
      '#12': 12,
      '12-bob': 12,
      'Глава 12': 12,
      'Том 2 Глава 12': 12,
      'Bölüm 12': 12,
      '12. Bölüm': 12,
      'Chương 12': 12,
      '第34話': 34,
      'الفصل 34': 34,
      '[S2] Episode 5': 5,
      'Vol. 3 Extra 2': null,
      'Side Story 4': null,
      'Volume 3 Extras': null,
      'The Gate': null,
      '': null,
    };
    names.forEach((name, number) {
      test('"$name"', () => expect(chapterNumberIn(name), number));
    });
  });

  test('the source is believed before the name', () {
    expect(chapterNumberOf(ch(36, 'The Gate', number: 34)), 34);
    expect(chapterNumberOf(ch(36, 'Ch. 34')), 34);
  });

  test('a half chapter is written with its half, a whole one without', () {
    expect(chapterNumberText(34), '34');
    expect(chapterNumberText(34.5), '34.5');
  });

  test('a number held as a float by the host is rounded', () {
    final json = {'episode': 3, 'label': 'x', 'number': 10.100000381469727};
    expect(EpisodeModel.fromJson(json).sourceNumber, 10.1);
    expect(EpisodeModel.fromJson(const {'episode': 3}).sourceNumber, isNull);
  });

  group('repeated numbers', () {
    test('one chapter from three groups is not a repeat', () {
      expect(
        repeatedNumbers([
          ch(1, 'Ch. 1', group: 'A'),
          ch(2, 'Ch. 1', group: 'B'),
          ch(3, 'Ch. 1', group: 'C'),
        ]),
        isEmpty,
      );
    });

    test('numbering that starts again in every volume or season is', () {
      expect(repeatedNumbers([ch(1, 'Vol. 1 Ch. 1'), ch(2, 'Vol. 2 Ch. 1')]), {
        1,
      });
      expect(repeatedNumbers([ch(1, 'S1 Ep. 1'), ch(2, 'S2 Ep. 1')]), {1});
    });
  });

  group('what the reader turns through', () {
    final list = [
      ch(1, 'Ch. 1', group: 'Flame'),
      ch(2, 'Ch. 1', group: 'Asura'),
      ch(3, 'Ch. 2', group: 'Flame'),
      ch(4, 'Ch. 2', group: 'Asura'),
      ch(5, 'Ch. 3', group: 'Asura'),
      ch(6, 'Notice', group: 'Asura'),
    ];
    List<int> places(List<EpisodeEntity> run) => [
      for (final c in run) c.episode,
    ];

    test('a chosen group is read alone', () {
      final run = readingRun(list, 2, group: 'Flame');
      expect(places(run.chapters), [1, 3]);
      expect(run.index, 1);
      expect(run.ends, isFalse, reason: 'another group has chapter 3');
    });

    test('without one each chapter comes once, from the group being read', () {
      final run = readingRun(list, 0);
      expect(places(run.chapters), [1, 3, 5, 6]);
      expect(run.index, 0);
      expect(run.ends, isTrue);
    });

    test('a volume only one group has is not left out', () {
      final run = readingRun([
        ch(1, 'Vol. 1 Ch. 1', group: 'Flame'),
        ch(2, 'Vol. 2 Ch. 1', group: 'Asura'),
      ], 0);
      expect(places(run.chapters), [1, 2]);
    });

    test('a list with one group is handed over as it is', () {
      final one = [ch(1, 'Ch. 1'), ch(2, 'Ch. 1')];
      expect(identical(readingRun(one, 1).chapters, one), isTrue);
    });
  });
}
