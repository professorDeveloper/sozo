import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';
import 'package:soplay/features/home/domain/home_rail.dart';
import 'package:soplay/features/user_lists/domain/entities/user_list_kind.dart';
import 'package:soplay/features/user_lists/domain/title_status.dart';

const _minute = 60000;

HistoryItem _episode(
  String url,
  int number, {
  required int at,
  int minutes = 10,
  int of = 24,
  int? next,
  bool finale = false,
  String provider = 'p',
}) => HistoryItem(
  contentUrl: url,
  provider: provider,
  title: url,
  isSerial: true,
  episodeNumber: number,
  positionMs: minutes * _minute,
  durationMs: of * _minute,
  watchedAt: at,
  place: 'S1 E$number',
  nextEpisode: next,
  nextPlace: next == null ? null : 'S2 E1',
  isFinale: finale,
);

HistoryItem _film(String url, {required int minutes, int at = 1}) =>
    HistoryItem(
      contentUrl: url,
      provider: 'p',
      title: url,
      isSerial: false,
      positionMs: minutes * _minute,
      durationMs: 100 * _minute,
      watchedAt: at,
    );

void main() {
  test('one row a title, newest first, on its latest episode', () {
    final shelf = continueWatching([
      _episode('a', 1, at: 1),
      _episode('b', 3, at: 2),
      _episode('a', 2, at: 3),
    ]);
    expect(shelf.map((e) => (e.item.contentUrl, e.episode)), [
      ('a', 2),
      ('b', 3),
    ]);
    expect(shelf.first.place, 'S1 E2');
    expect(shelf.first.left, const Duration(minutes: 14));
  });

  test('left during the credits, it offers the next episode', () {
    final entry = continueEntry(_episode('a', 4, at: 1, minutes: 23, next: 5))!;
    expect(entry.isUpNext, isTrue);
    expect(entry.episode, 5);
    expect(entry.place, 'S2 E1');
    expect(entry.progress, 0);
    expect(entry.left, isNull);
  });

  test('a finished series and a finished film leave the shelf', () {
    expect(
      continueWatching([
        _episode('a', 12, at: 1, minutes: 24, finale: true),
        _film('f', minutes: 97),
      ]),
      isEmpty,
    );
    expect(continueWatching([_film('f', minutes: 40)]), hasLength(1));
  });

  test('a short clip is not over just because little of it is left', () {
    expect(isOver(_episode('a', 1, at: 1, minutes: 4, of: 5)), isFalse);
  });

  test('coming back, Continue Watching leads and nothing is lost', () {
    expect(HomeRail.returning.first, HomeRail.resume);
    expect(HomeRail.returning.toSet(), HomeRail.defaults.toSet());
    expect(HomeRail.returning, hasLength(HomeRail.defaults.length));
  });

  group('status', () {
    TitleStatuses statuses({Map<UserListKind, Set<String>> chosen = const {}}) =>
        TitleStatuses(
          chosen: chosen,
          history: [
            _episode('going', 2, at: 1),
            _episode('ended', 12, at: 1, minutes: 24, finale: true),
            _episode('waiting', 6, at: 1, minutes: 24),
            _film('film', minutes: 98),
          ],
        );

    test('follows the history when nothing was said', () {
      final s = statuses();
      expect(s.isIn(UserListKind.watching, 'going'), isTrue);
      expect(s.isIn(UserListKind.watching, 'waiting'), isTrue);
      expect(s.isIn(UserListKind.watched, 'ended'), isTrue);
      expect(s.isIn(UserListKind.watched, 'film'), isTrue);
      expect(s.isIn(UserListKind.watching, 'never opened'), isFalse);
    });

    test('what the viewer said wins', () {
      final s = statuses(
        chosen: {
          UserListKind.dropped: {'going'},
        },
      );
      expect(s.isIn(UserListKind.dropped, 'going'), isTrue);
      expect(s.isIn(UserListKind.watching, 'going'), isFalse);
    });
  });
}
