import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/navigation/app_tab.dart';
import 'package:soplay/core/network/edition_interceptor.dart';
import 'package:soplay/features/extensions/presentation/repo_file_import.dart';
import 'package:soplay/features/home/domain/home_rail.dart';

const _store = Edition(store: true);
const _full = Edition(store: false);

/// One id of every kind the app has ever saved.
const excludedProviders = [
  'vidapi',
  'asilmedia',
  'cs:Films',
  'an:123',
  'mn:456',
  'my:789',
  'zg:site',
  'st:addon',
];

const _lawful = [
  'jf:home',
  Edition.archiveId,
  'cat:tmdb',
  'cat:anilist',
  'local',
];

class _Answer extends Interceptor {
  final sent = <String>[];

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    sent.add(options.path);
    handler.resolve(Response(requestOptions: options, statusCode: 200));
  }
}

void main() {
  test('the app asks the compiled constant', () {
    expect(Edition.app.store, kStoreEdition);
    expect(Edition.app.store, const bool.fromEnvironment('SOZO_STORE'));
  });

  test('a catalogue title offers no Play in the store build', () {
    expect(_store.plays('cat:tmdb'), isFalse);
    expect(_store.plays(Edition.archiveId), isTrue);
    expect(_store.plays('jf:home'), isTrue);
    expect(_full.plays('cat:tmdb'), isTrue);
  });

  test('sources', () {
    for (final id in _lawful) {
      expect(_store.allowsProvider(id), isTrue, reason: id);
    }
    for (final id in [...excludedProviders, 'JF:home', ' jf:home', 'x', '']) {
      expect(_store.allowsProvider(id), isFalse, reason: id);
      expect(_full.allowsProvider(id), isTrue, reason: id);
    }
    expect(_store.allowsProvider(null), isFalse);
    expect(_full.allowsProvider(null), isTrue);
  });

  test('a saved list', () {
    final rows = [...excludedProviders, ..._lawful];
    expect(_store.only(rows, (id) => id), _lawful);
    expect(_full.only(rows, (id) => id), same(rows));
  });

  test('the source to open on', () {
    expect(_store.startOn('', const []), 'cat:tmdb');
    expect(_store.startOn('', ['jf:a']), 'cat:tmdb');
    expect(_store.startOn('', ['jf:a', 'ia:archive']), 'ia:archive');
    expect(_store.startOn('jf:a', ['jf:a', 'ia:archive']), 'jf:a');
    expect(_store.startOn('jf:gone', ['ia:archive']), 'ia:archive');
    expect(_store.startOn('cat:anilist', ['ia:archive']), 'cat:anilist');
    expect(_full.providerOr('', fullDefault: 'vidapi'), 'vidapi');
    expect(_store.providerOr('', fullDefault: 'vidapi'), 'cat:tmdb');
    expect(_store.providerOr('cs:x', fullDefault: 'vidapi'), 'cat:tmdb');
  });

  test('tabs and home rows, whatever an old version stored', () {
    final tabs = [for (final id in TabId.values) id.name];
    expect([
      for (final t in sanitizeTabOrder(tabs, edition: _store)) t.name,
    ], isNot(anyElement(isIn(['shorts', 'liveTv', 'buff']))));
    expect(
      sanitizeTabOrder(['shorts', 'liveTv', 'buff'], edition: _store),
      isNot(anyElement(isIn([TabId.shorts, TabId.liveTv, TabId.buff]))),
    );
    if (!kStoreEdition) {
      expect(
        sanitizeTabOrder(['home', 'shorts', 'profile'], edition: _full),
        contains(TabId.shorts),
      );
    }

    final rails = [for (final r in HomeRail.values) r.id];
    for (final stored in [
      rails,
      const <String>[],
      const ['live_tv'],
    ]) {
      expect(
        sanitizeRailOrder(stored, edition: _store),
        isNot(contains(HomeRail.liveTv)),
      );
    }
    expect(sanitizeRailOrder(rails, edition: _full), contains(HomeRail.liveTv));
  });

  test('extension repository files are not opened', () {
    expect(RepoFileImport.opensFiles(_store, mobile: true), isFalse);
    expect(RepoFileImport.opensFiles(_full, mobile: true), isTrue);
    expect(RepoFileImport.opensFiles(_full, mobile: false), isFalse);
  });

  group('calls to our server', () {
    late _Answer server;

    Dio client(Edition edition) => Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..interceptors.addAll([
        EditionInterceptor(edition: edition),
        server = _Answer(),
      ]);

    test('nothing that serves sources leaves the phone', () async {
      final dio = client(_store);
      for (final path in [
        '/contents/home',
        '/contents/search',
        '/contents/providers',
        '/contents/media/resolve',
        '/contents/subtitles/search',
        '/contents/recap/../home',
        '/contentsx',
        '/live-tv',
        '/shorts',
        '/banners',
        '/app/version',
        '/auth/device/approve',
        '/something-new',
        'https://api.test/contents/home',
        'https://elsewhere.test/auth/me',
      ]) {
        await expectLater(
          dio.get<Object?>(path),
          throwsA(isA<DioException>()),
          reason: path,
        );
      }
      expect(server.sent, isEmpty);
    });

    test('accounts, lists, catalogues and reports do', () async {
      final dio = client(_store);
      const paths = [
        '/auth/me',
        '/catalogue/tmdb/home',
        '/contents/trailer',
        '/reports',
        '/social/blocks',
        '/support',
        '/watch-party/ABC',
      ];
      for (final path in paths) {
        await dio.get<Object?>(path);
      }
      expect(server.sent, paths);
    });

    test('the full app sends everything', () async {
      final dio = client(_full);
      await dio.get<Object?>('/contents/home');
      await dio.get<Object?>('https://elsewhere.test/x');
      expect(server.sent, hasLength(2));
    });
  });

  // The iOS script swaps the permission texts by language and stops on a
  // missing one; this says so before a release does.
  test('every iOS language has the permission texts of this edition', () {
    final languages = [
      for (final d in Directory('ios/Runner').listSync())
        if (d.path.endsWith('.lproj') &&
            File('${d.path}/InfoPlist.strings').existsSync())
          d.path.split('/').last.replaceAll('.lproj', ''),
    ];
    expect(languages, isNotEmpty);
    for (final use in ['camera', 'photo']) {
      final named = {
        for (final m in RegExp('^"([^"]+)" = ', multiLine: true).allMatches(
          File('tool/store/${use}_usage.strings').readAsStringSync(),
        ))
          m.group(1),
      };
      expect(named, containsAll(['Base', ...languages]), reason: use);
    }
    // A file the project does not name is not in the app.
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    for (final language in languages) {
      expect(project, contains('$language.lproj/InfoPlist.strings'));
    }
  });

  test('the full app still opens on its own default', () {
    expect(AppConstants.defaultProviderId, isNotEmpty);
    expect(_store.allowsProvider(AppConstants.defaultProviderId), isFalse);
    expect(jsonEncode(_full.only(const ['a'], (e) => e)), '["a"]');
  });
}
