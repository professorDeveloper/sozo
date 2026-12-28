// Installs every plugin of real CloudStream repos on a device and reports which
// ones load. Needs an Android device and the network; not part of CI.
//   flutter test integration_test/cloudstream_plugins_test.dart -d <device>
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:soplay/core/cloudstream/cloudstream_channel.dart';

const _repos = String.fromEnvironment(
  'CS_REPOS',
  defaultValue:
      'https://raw.githubusercontent.com/phisher98/cloudstream-extensions-phisher/refs/heads/builds/repo.json',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('plugins load', (tester) async {
    await tester.runAsync(() async {
      for (final repo in _repos.split(',')) {
        final listing = await CloudStreamChannel.listRepoPlugins(repo);
        final plugins = (listing['plugins'] as List? ?? const [])
            .whereType<Map>()
            .toList();
        var ok = 0;
        for (final p in plugins) {
          final name = '${p['internalName']}';
          Map<String, dynamic> res;
          try {
            res = await CloudStreamChannel.installPlugin(
              repo,
              name,
            ).timeout(const Duration(seconds: 60));
          } catch (e) {
            res = {'threw': '$e'};
          }
          final loaded = ((res['pluginCount'] as num?) ?? 0) > 0;
          if (loaded) ok++;
          debugPrint(
            'CSTEST ${loaded ? 'OK' : 'FAIL'} $name ${loaded ? '' : jsonEncode(res)}',
          );
        }
        debugPrint('CSTEST TOTAL $ok/${plugins.length} $repo');
      }
      final providers = await CloudStreamChannel.listProviders();
      debugPrint('CSTEST PROVIDERS ${providers.length}');
    });
  }, timeout: const Timeout(Duration(minutes: 30)));
}
