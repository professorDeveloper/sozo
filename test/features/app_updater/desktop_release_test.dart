// A computer is told about a newer version, quietly, and only when there is
// one for it.
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/core/system/desktop_window.dart';
import 'package:soplay/features/app_updater/data/desktop_release.dart';
import 'package:soplay/features/app_updater/presentation/widgets/new_version_notice.dart';

import '../../support/desktop_app.dart';

Map<String, Object?> _published(
  String tag, {
  List<String> files = const ['Sozo-Windows-Setup.exe', 'Sozo-macOS.dmg'],
  String? page,
  bool draft = false,
  bool prerelease = false,
}) => {
  'tag_name': tag,
  'html_url':
      page ?? 'https://github.com/professorDeveloper/sozo/releases/tag/$tag',
  'draft': draft,
  'prerelease': prerelease,
  'assets': [
    for (final name in files) {'name': name},
  ],
};

class _Server implements HttpClientAdapter {
  _Server(this.answer);
  final Object? answer;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => answer == null
      ? throw DioException(requestOptions: options)
      : ResponseBody.fromString(
          jsonEncode(answer),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
  @override
  void close({bool force = false}) {}
}

void main() {
  tearDown(() => DesktopRelease.newer.value = null);

  DesktopRelease? read(
    Object? answer, {
    String running = '3.2.1',
    TargetPlatform platform = TargetPlatform.windows,
  }) => DesktopRelease.read(answer, running: running, platform: platform);

  test('only what is newer, number by number', () {
    expect(read(_published('v3.2.2'))?.version, '3.2.2');
    expect(read(_published('v3.10.0'), running: '3.9.9')?.version, '3.10.0');
    expect(read(_published('v3.2.1')), isNull);
    expect(read(_published('v3.2.1+10')), isNull);
    expect(read(_published('v3.1.9')), isNull);
    expect(read(_published('v2.9.9')), isNull);
  });

  test('only with a file for this system', () {
    final phone = _published('v4.0.0', files: ['Sozo-universal.apk']);
    expect(read(phone), isNull);
    final windows = _published('v4.0.0', files: ['Sozo-Windows-Setup.exe']);
    expect(read(windows), isNotNull);
    expect(read(windows, platform: TargetPlatform.linux), isNull);
    expect(read(windows, platform: TargetPlatform.android), isNull);
  });

  test('nothing unfinished, and no other address than the app\'s own', () {
    expect(read(_published('v4.0.0', draft: true)), isNull);
    expect(read(_published('v4.0.0', prerelease: true)), isNull);
    expect(
      read(_published('v4.0.0', page: 'https://example.com/sozo.exe')),
      isNull,
    );
    expect(read(_published('nightly')), isNull);
    for (final junk in [null, 'gone', <Object>[], <String, Object?>{}]) {
      expect(read(junk), isNull);
    }
  });

  group('in the title strip', () {
    setUpAll(prepareTranslations);

    Future<void> pump(WidgetTester tester, Object? answer) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.runAsync(
        () => DesktopRelease.check(
          dio: Dio()..httpClientAdapter = _Server(answer),
          running: '3.2.1',
        ),
      );
      debugDefaultTargetPlatformOverride = null;
      await tester.pumpWidget(
        desktopApp(
          home: const Column(
            children: [WindowTitleBar(notice: NewVersionNotice())],
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('says the version and offers the page', (tester) async {
      await pump(tester, _published('v3.3.0'));
      expect(find.text('New version 3.3.0  ·  Download'), findsOneWidget);
      expect(
        DesktopRelease.newer.value?.page.toString(),
        'https://github.com/professorDeveloper/sozo/releases/tag/v3.3.0',
      );
    });

    testWidgets('nothing when offline or up to date', (tester) async {
      await pump(tester, null);
      expect(find.textContaining('Download'), findsNothing);
      await pump(tester, _published('v3.2.1'));
      expect(find.textContaining('Download'), findsNothing);
    });
  });

  testWidgets('pages are told the height under the strip', (tester) async {
    setWindow(tester, const Size(1366, 768));
    late Size seen;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            const SizedBox(height: 30),
            Expanded(
              child: WindowContent(
                child: Builder(
                  builder: (context) {
                    seen = MediaQuery.sizeOf(context);
                    return const SizedBox.expand();
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
    expect(seen, const Size(1366, 738));
  });
}
