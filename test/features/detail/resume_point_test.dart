// Where another source picks a title up from.
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/detail/domain/services/resume_point.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';

HistoryItem _row({
  bool serial = true,
  int? episode,
  int at = 0,
  int of = 24 * 60000,
  String? place,
  int? next,
  String? nextPlace,
  bool finale = false,
}) => HistoryItem(
  contentUrl: 'u',
  provider: 'src',
  title: 't',
  watchedAt: 1,
  isSerial: serial,
  episodeNumber: episode,
  positionMs: at,
  durationMs: of,
  place: place,
  nextEpisode: next,
  nextPlace: nextPlace,
  isFinale: finale,
);

void main() {
  test('nothing watched starts at the start', () {
    final point = ResumePoint.of(null);
    expect(point.episode, isNull);
    expect(point.at, Duration.zero);
  });

  test('a film goes on from where it was left', () {
    final point = ResumePoint.of(
      _row(serial: false, at: 50 * 60000, of: 110 * 60000),
    );
    expect(point.episode, isNull);
    expect(point.at, const Duration(minutes: 50));
  });

  test('a film that is over starts again', () {
    final point = ResumePoint.of(
      _row(serial: false, at: 109 * 60000, of: 110 * 60000),
    );
    expect(point.at, Duration.zero);
  });

  test('a chapter that was read goes on to the next one', () {
    const row = HistoryItem(
      contentUrl: 'u',
      provider: 'mn:x',
      title: 't',
      isSerial: true,
      episodeNumber: 34,
      positionMs: 19,
      durationMs: 20,
      watchedAt: 1,
      mediaType: 'manga',
    );
    expect(ResumePoint.of(row, read: true).episode, 35);
    expect(ResumePoint.of(row).episode, 34);
  });

  test('an episode keeps its season and its minute', () {
    final point = ResumePoint.of(
      _row(episode: 17, at: 9 * 60000, place: 'S2 E5'),
    );
    expect(point.episode, 17);
    expect(point.place, (season: 2, number: 5));
    expect(point.at, const Duration(minutes: 9));
  });

  test('a finished episode offers the next one, from its start', () {
    final point = ResumePoint.of(
      _row(
        episode: 12,
        at: 24 * 60000,
        place: 'S1 E12',
        next: 13,
        nextPlace: 'S2 E1',
      ),
    );
    expect(point.episode, 13);
    expect(point.place, (season: 2, number: 1));
    expect(point.at, Duration.zero);
  });

  test('a finished finale is offered again, from its start', () {
    final point = ResumePoint.of(
      _row(episode: 28, at: 24 * 60000, finale: true),
    );
    expect(point.episode, 28);
    expect(point.at, Duration.zero);
  });
}
