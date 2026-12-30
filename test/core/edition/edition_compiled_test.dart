// The build itself: flutter test --dart-define=SOZO_STORE=true test/core/edition
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/aniyomi/aniyomi_channel.dart';
import 'package:soplay/core/cloudstream/cloudstream_channel.dart';
import 'package:soplay/core/deeplink/deeplink_links.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/core/manga/manga_channel.dart';
import 'package:soplay/core/router/app_router.dart';
import 'package:soplay/core/torrent/torrent_engine.dart';
import 'package:soplay/features/auth/data/services/google_auth_service.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/extensions/data/mangayomi_runtime.dart';
import 'package:soplay/features/extensions/presentation/repo_file_import.dart';
import 'package:soplay/features/profile/presentation/settings_index.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final configuration = AppRouter.router.configuration;
  final paths = [
    for (final r in configuration.routes)
      if (r is GoRoute) r.path,
  ];

  test(
    'the full app has no gate and no page for it',
    () {
      expect(Edition.app.store, isFalse);
      expect(paths, isNot(contains(Edition.unavailablePath)));
      expect(
        parseDeeplink(Uri.parse('sozo://pair/ABCD'))?.location,
        '/link-tv?code=ABCD',
      );
      expect(const SettingsScope().store, isFalse);
    },
    skip: kStoreEdition ? 'the App Store edition' : false,
  );

  final onlyStore = kStoreEdition
      ? false
      : 'needs --dart-define=SOZO_STORE=true';

  testWidgets('the app router itself is gated', (tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox.shrink();
        },
      ),
    );
    Future<String?> asked(String path, [Object? extra]) async =>
        configuration.topRedirect(
          context,
          GoRouterState(
            configuration,
            uri: Uri.parse(path),
            matchedLocation: path,
            fullPath: path,
            pathParameters: const {},
            extra: extra,
            pageKey: ValueKey<String>(path),
          ),
        );

    expect(paths, contains(Edition.unavailablePath));
    expect(await asked('/torrents'), Edition.unavailablePath);
    expect(await asked('/providers'), Edition.unavailablePath);
    expect(
      await asked(
        '/detail',
        const DetailArgs(contentUrl: 'u', provider: 'vidapi'),
      ),
      Edition.unavailablePath,
    );
    expect(await asked('/main'), isNull);
  }, skip: !kStoreEdition);

  test('no extension host, torrent engine or script runtime', () {
    expect(CloudStreamChannel.isSupported, isFalse);
    expect(AniyomiChannel.isSupported, isFalse);
    expect(MangaChannel.isSupported, isFalse);
    expect(MangayomiRuntime.isSupported, isFalse);
    expect(JsRuntimeService.isSupported, isFalse);
    expect(TorrentEngine().isSupported, isFalse);
    expect(RepoFileImport.isSupported, isFalse);
    expect(GoogleAuthService.isSupported, isFalse);
  }, skip: onlyStore);

  test('links, settings', () {
    expect(
      parseDeeplink(Uri.parse('sozo://pair/ABCD'))?.location,
      Edition.unavailablePath,
    );
    expect(const SettingsScope().store, isTrue);
  }, skip: onlyStore);
}
