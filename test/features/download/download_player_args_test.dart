import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/download/domain/entities/download_item.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/presentation/download_player_args.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/data/history_sync_remote_data_source.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/history/presentation/history_picture.dart';

import 'offline_fakes.dart';

const _minute = 60 * 1000;

HistoryItem _watched(
  DownloadItem item,
  int minutes, {
  int of = 24,
  int at = 1,
  bool asFilm = false,
}) => HistoryItem(
  contentUrl: item.contentUrl,
  provider: item.provider,
  title: item.title,
  isSerial: item.isSerial && !asFilm,
  episodeNumber: asFilm ? null : item.episodeNumber,
  positionMs: minutes * _minute,
  durationMs: of * _minute,
  watchedAt: at,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late MemoryDownloads downloads;
  final history = HistoryService();

  setUpAll(() async {
    await getIt.reset();
    dir = await Directory.systemTemp.createTemp('sozo_download_args_');
    Hive.init(dir.path);
    await Hive.openBox(AppConstants.historyBox);
  });

  tearDownAll(() async {
    await getIt.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  void onDisk(List<DownloadItem> items) {
    downloads = MemoryDownloads(items);
    for (final item in items) {
      downloads.paths[item.id] = '/saved/${item.id}/video.mp4';
    }
    getIt.registerSingleton(GetDownloadsUseCase(downloads));
  }

  setUp(() async {
    await getIt.reset();
    await Hive.box(AppConstants.historyBox).clear();
    getIt.registerSingleton<HistoryService>(history);
  });

  test('a film goes on from where it was left', () async {
    final film = movie();
    onDisk([film]);
    await history.save(_watched(film, 40, of: 120));

    final args = downloadPlayerArgs(film)!;
    expect(args.resumePosition, const Duration(minutes: 40));
    expect(args.movieUrl, '/saved/${film.id}/video.mp4');
  });

  test('a film watched to its credits starts over', () async {
    final film = movie();
    onDisk([film]);
    await history.save(_watched(film, 119, of: 120));
    expect(downloadPlayerArgs(film)!.resumePosition, Duration.zero);
  });

  test('an episode opens as itself, among the ones on disk', () async {
    onDisk([episode(1), episode(3), episode(7)]);
    await history.save(_watched(episode(3), 10));

    final args = downloadPlayerArgs(episode(3))!;
    expect(args.title, 'Show');
    expect(args.episodes.map((e) => e.episode), [1, 3, 7]);
    expect(args.initialEpisodeIndex, 1);
    expect(args.resumePosition, const Duration(minutes: 10));
    expect(args.movieUrl, isNull);
  });

  test('an episode does not start at the minute of another', () async {
    onDisk([episode(1), episode(2)]);
    // Filed under the series url by the versions before.
    await history.save(_watched(episode(1), 15, asFilm: true));
    expect(downloadPlayerArgs(episode(2))!.resumePosition, Duration.zero);
  });

  test('the history gets an address any device can open', () {
    final film = movie(picture: 'https://img.test/film.jpg');
    onDisk([film]);
    downloads.pictures[film.id] = '/saved/${film.id}/thumbnail.jpg';
    expect(downloadPlayerArgs(film)!.thumbnail, 'https://img.test/film.jpg');
  });

  test('this device draws the picture saved with the film', () {
    final film = movie();
    onDisk([film]);
    final row = _watched(film, 40, of: 120);
    expect(historyPicture(row), isNull);
    downloads.pictures[film.id] = '/saved/${film.id}/thumbnail.jpg';
    expect(historyPicture(row), '/saved/${film.id}/thumbnail.jpg');
  });

  test('a file path never leaves for the account', () {
    HistorySyncItem row(String picture) =>
        HistorySyncItem(provider: 'old', thumbnail: picture);
    for (final path in [
      '/data/user/0/app/thumbnail.jpg',
      'file:///var/mobile/thumbnail.jpg',
      r'C:\Users\me\thumbnail.jpg',
    ]) {
      expect(row(path).toJson(), isNot(contains('thumbnail')));
    }
    expect(
      row('https://img.test/film.jpg').toJson()['thumbnail'],
      'https://img.test/film.jpg',
    );
  });

  test('a file that is gone opens nothing', () {
    final film = movie();
    onDisk([film]);
    downloads.paths.clear();
    expect(downloadPlayerArgs(film), isNull);
  });

  test(
    'an episode once filed as a film does not hide the later ones',
    () async {
      await history.save(_watched(episode(1), 15, at: 1, asFilm: true));
      await history.save(_watched(episode(4), 5, at: 2));
      expect(history.get(episode(1).contentUrl)?.episodeNumber, 4);
    },
  );
}
