import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/features/detail/data/title_synopsis.dart';

class _Tmdb implements HttpClientAdapter {
  final asked = <Uri>[];
  String overview = 'Эльфийка идёт дальше.';
  bool down = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    asked.add(options.uri);
    return ResponseBody.fromString(
      jsonEncode({'overview': overview}),
      down ? 502 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _Tmdb tmdb;
  late TitleSynopsis synopsis;

  setUp(() {
    tmdb = _Tmdb();
    synopsis = TitleSynopsis(
      Dio(BaseOptions(baseUrl: 'https://api.test'))..httpClientAdapter = tmdb,
    );
  });

  test('is asked for once, under the name TMDB has for the language', () async {
    expect(await synopsis.load('ru', tmdbId: 5, isTv: true), tmdb.overview);
    await synopsis.load('ru', tmdbId: 5, isTv: true);
    await synopsis.load('yue', tmdbId: 5, isTv: false);
    expect(
      [for (final u in tmdb.asked) '${u.path}?${u.query}'],
      ['/tmdb/tv/5?language=ru', '/tmdb/movie/5?language=zh-HK'],
    );
  });

  test('that nobody wrote is not asked for again', () async {
    tmdb.overview = '';
    expect(await synopsis.load('uz', tmdbId: 5, isTv: true), '');
    expect(synopsis.held('uz', tmdbId: 5, isTv: true), '');
  });

  test('that could not be asked for is', () async {
    tmdb.down = true;
    expect(await synopsis.load('ru', tmdbId: 5, isTv: true), isNull);
    expect(synopsis.held('ru', tmdbId: 5, isTv: true), isNull);
  });

  test('English is told from its neighbours', () {
    expect(
      TitleSynopsis.isEnglish(
        'A hacker learns from mysterious rebels about the true nature of his '
        'reality and his role in the war against its controllers.',
      ),
      isTrue,
    );
    for (final other in [
      'Хакер узнаёт от повстанцев правду о своей реальности.',
      'Bir hacker, gerçekliğin doğasını ve kontrolcülere karşı savaşı öğrenir.',
      'Ein Hacker erfährt von mysteriösen Rebellen die Wahrheit über seine Welt.',
      'Een hacker leert van rebellen over de ware aard van zijn werkelijkheid.',
      'Her gün aynı işe giden bir adam için her şey bir gecede değişir.',
      'Dasturchi atrofidagi dunyo haqiqiy emasligini bilib qoladi.',
      '',
    ]) {
      expect(TitleSynopsis.isEnglish(other), isFalse, reason: other);
    }
  });

  test('a later season is told from a show, a film and a first season', () {
    for (final title in [
      'Hero Season 2',
      'Hero 2nd Season',
      'Hero 3-fasl',
      'Герой 2 сезон',
      'Hero S2',
    ]) {
      expect(TitleSynopsis.isLaterSeason(title), isTrue, reason: title);
    }
    for (final title in [
      'Hero',
      'Hero Season 1',
      'Season of the Witch',
      '9-1-1',
      '21st Century Hero',
    ]) {
      expect(TitleSynopsis.isLaterSeason(title), isFalse, reason: title);
    }
  });
}
