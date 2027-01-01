// What the settings search finds, and that no settings row is left out of it.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/profile/presentation/settings_index.dart';

/// Files that draw settings-style rows and are not settings. Everything else
/// that does must be the [SettingsPlace.file] of something in the index.
const _notSettings = {
  // The rows themselves.
  'lib/features/profile/presentation/widgets/settings_tiles.dart',
  // Doors out of Profile, and the desktop layout of the same rows.
  'lib/features/profile/presentation/pages/profile_page.header.dart',
  'lib/features/profile/presentation/pages/profile_page.hub.dart',
  'lib/features/profile/presentation/pages/profile_page.sections.dart',
  'lib/features/profile/presentation/pages/library_page.dart',
  'lib/features/profile/presentation/pages/activity_page.dart',
  'lib/features/profile/presentation/widgets/contributors_section.dart',
  'lib/features/main/presentation/pages/main_page.dart',
  // Part of the Player page, indexed there as "Controls style".
  'lib/features/profile/presentation/widgets/player_controls_style_section.dart',
  // One server, one profile, one request: forms, not settings.
  'lib/features/jellyfin/presentation/pages/jellyfin_connect_page.dart',
  'lib/features/jellyfin/presentation/pages/jellyfin_servers_page.dart',
  'lib/features/jellyfin/presentation/widgets/jellyfin_widgets.dart',
  'lib/features/stremio/presentation/pages/stremio_addons_page.dart',
  'lib/features/profiles/presentation/pages/household_profile_edit_page.dart',
  'lib/features/support/presentation/pages/support_new_page.dart',
  // Options of the thing on screen: a source, a search, a party, a title.
  'lib/features/extensions/presentation/widgets/source_settings_sheet.dart',
  'lib/features/manga/presentation/pages/manga_source_settings_page.dart',
  'lib/features/manga/presentation/pages/reader_page.dart',
  'lib/features/torrent/presentation/widgets/torrent_filter_sheet.dart',
  'lib/features/tracker/presentation/widgets/follow_bell.dart',
  'lib/features/watch_party/presentation/widgets/party_host_settings.dart',
  'lib/features/desktop_share/presentation/pages/desktop_share_page.dart',
};

/// Rows of an indexed page that are not worth finding by name.
const _notSearchable = {
  // Facts and links on the About page.
  'profile.developer', 'profile.server',
  // There only while a newer version is out.
  'update.new_version',
  // Makes a new profile; "Manage profiles" is the result for it.
  'profiles.add',
  // One per profile, with its name in the title.
  'profiles.biometric_toggle',
  // Said when there is nobody blocked.
  'social.blocked_empty',
  // What can be done with one download.
  'downloads.open_title', 'downloads.relink', 'downloads.delete_downloads',
};

final _row = RegExp(
  r'(Settings(Nav|Switch|Dropdown)Tile|SwitchListTile|_ActionRow|_Row)\b',
);

/// A row's title: `title: 'a.b'.tr(` or `title: Text('a.b'.tr(`.
final _title = RegExp(
  r"\btitle:\s*(?:Text\(\s*)?'([a-z_]+\.[a-z0-9_]+)'\.tr\(",
);

/// Titles that name a page or a dialog rather than a row.
final _chrome = RegExp(
  r"(AppBar|SettingsPageScaffold|AlertDialog|SimpleDialog)\((?:(?!Settings\w+Tile\().)*?\btitle:\s*(?:Text\(\s*)?'([a-z_]+\.[a-z0-9_]+)'",
  dotAll: true,
);

Map<String, dynamic> _translations(String code) =>
    jsonDecode(File('assets/translations/$code.json').readAsStringSync())
        as Map<String, dynamic>;

void _speak(String code) => Localization.load(
  Locale(code),
  translations: Translations(_translations(code)),
);

const _iphone = SettingsScope(ios: true, controlsStyle: true, signedIn: true);
const _android = SettingsScope(
  android: true,
  engineChoice: true,
  hostsExtensions: true,
  sourceDns: true,
);
const _tv = SettingsScope(android: true, tv: true, winter: true);
const _desktop = SettingsScope(desktop: true);

List<String> _find(String query, [SettingsScope scope = _iphone]) => [
  for (final hit in searchSettings(query, scope))
    (hit.entry ?? hit.place).title,
];

void main() {
  final keys = {
    for (final place in settingsPlaces) ...{
      place.title,
      for (final entry in place.entries) entry.title,
    },
  };

  group('nothing is left out', () {
    final files = {for (final place in settingsPlaces) ?place.file};

    test('every page with settings rows is in the index', () {
      final drawing = [
        for (final f in Directory('lib/features').listSync(recursive: true))
          if (f is File && f.path.endsWith('.dart'))
            if (RegExp(
              r'Settings(Nav|Switch|Dropdown)Tile|SettingsPageScaffold|SwitchListTile',
            ).hasMatch(f.readAsStringSync()))
              f.path,
      ];
      expect(drawing, isNotEmpty);
      final unknown = [
        for (final path in drawing)
          if (!files.contains(path) && !_notSettings.contains(path)) path,
      ];
      expect(
        unknown,
        isEmpty,
        reason:
            'Add a SettingsPlace for the page to settings_index.dart, or name '
            'it in _notSettings here with the reason.',
      );
      for (final path in {...files, ..._notSettings}) {
        expect(File(path).existsSync(), isTrue, reason: '$path has moved');
      }
    });

    for (final path in files) {
      test('every row of ${path.split('/').last}', () {
        final source = File(path).readAsStringSync();
        expect(_row.hasMatch(source) || path.contains('about'), isTrue);
        final chrome = {
          for (final m in _chrome.allMatches(source)) m.group(2)!,
        };
        final missing = {
          for (final m in _title.allMatches(source)) m.group(1)!,
        }.difference({...keys, ...chrome, ..._notSearchable});
        expect(
          missing,
          isEmpty,
          reason: 'Add a SettingsEntry for each to settings_index.dart.',
        );
      });
    }

    test('every key it names is translated', () {
      final en = _translations('en');
      String? at(String key) {
        final [section, name] = key.split('.');
        final value = (en[section] as Map?)?[name];
        return value is String ? value : null;
      }

      for (final place in settingsPlaces) {
        for (final e in [place, ...place.entries]) {
          expect(at(e.title), isNotNull, reason: e.title);
          if (e.about != null) expect(at(e.about!), isNotNull, reason: e.about);
          for (final t in e.topics) {
            expect(at('settings_search.words_$t'), isNotNull, reason: t);
          }
        }
        expect(at(place.under), isNotNull, reason: place.under);
      }
    });

    test('every page it opens has a route', () {
      final index = File(
        'lib/features/profile/presentation/settings_index.dart',
      ).readAsStringSync();
      final router = File('lib/core/router/app_router.dart').readAsStringSync();
      final routes = RegExp(r"_route\('([^']+)'\)").allMatches(index).toList();
      expect(routes, isNotEmpty);
      for (final m in routes) {
        expect(router, contains("path: '${m.group(1)}'"));
      }
    });
  });

  group('finding', () {
    setUp(() => _speak('en'));

    test('by name, the closest name first', () {
      expect(_find('default speed').first, 'profile.default_speed');
      expect(_find('Player').first, 'profile.section_player');
      expect(_find('backup').first, 'backup.title');
    });

    test('by the line under the name', () {
      expect(_find('interface language'), contains('profile.language'));
    });

    test('by what else it is called', () {
      expect(_find('autoplay'), contains('profile.auto_next_episode'));
      expect(_find('amoled'), contains('appearance.darkness_black'));
      expect(_find('password'), contains('app_lock.app_lock'));
      expect(_find('captions'), contains('player.subtitle_style'));
    });

    test('a page and a row together', () {
      expect(_find('player speed'), contains('profile.default_speed'));
      // The page's name alone is not a list of everything on it.
      expect(_find('player'), isNot(contains('profile.default_speed')));
    });

    test('two letters start a word', () {
      expect(_find('op'), contains('profile.auto_skip_intro'));
      expect(_find('op'), isNot(contains('profile.long_press_boost')));
    });

    test('nothing for nothing, and nothing for nonsense', () {
      expect(_find('  '), isEmpty);
      expect(_find('qqqqq'), isEmpty);
    });

    test('says where a row lives', () {
      final hit = searchSettings('default speed', _iphone).first;
      expect(hit.path, 'Settings › Player');
      expect(searchSettings('discord', _iphone).first.path, 'Connections');
      expect(searchSettings('18+', _iphone).first.path, 'Settings');
    });

    test('a heading in capitals reads as a name', () {
      final hit = searchSettings('accent', _iphone).first;
      expect(hit.title, 'Accent colour');
      expect(settingLabel('OYNATICI KONTROL STİLİ'), 'Oynatıcı kontrol stili');
      expect(settingLabel('DNS'), 'DNS');
      expect(settingLabel('播放器控制樣式'), '播放器控制樣式');
    });
  });

  group('only where it exists', () {
    setUp(() => _speak('en'));

    test('picture in picture is on Android phones', () {
      expect(_find('picture in picture', _android), ['profile.auto_pip']);
      expect(_find('picture in picture'), isEmpty);
      expect(_find('picture in picture', _tv), isEmpty);
    });

    test('what only a push brings is not offered on an iPhone', () {
      expect(_find('streak', _android), contains('release_notify.type_streak'));
      expect(_find('streak'), isNot(contains('release_notify.type_streak')));
    });

    test('the iOS control styles, the Android engines', () {
      expect(_find('liquid glass'), contains('profile.controls_style'));
      expect(
        _find('liquid glass', _android),
        isNot(contains('profile.controls_style')),
      );
      expect(_find('mpv', _android), contains('profile.player_engine_section'));
      expect(_find('mpv'), isEmpty);
    });

    test('the window bar is on a desktop, the snow never on a TV', () {
      expect(_find('window bar', _desktop), ['profile.native_window_bar']);
      expect(_find('window bar'), isEmpty);
      expect(_find('falling snow', _tv), isEmpty);
      expect(
        _find('falling snow', const SettingsScope(ios: true, winter: true)),
        ['appearance.winter_snow'],
      );
    });

    test('friends privacy needs an account, and is not for kids', () {
      expect(_find('blocked'), contains('social.blocked_title'));
      expect(
        _find('blocked', const SettingsScope(ios: true)),
        isNot(contains('social.blocked_title')),
      );
      expect(
        _find('adult', const SettingsScope(ios: true, kids: true)),
        isEmpty,
      );
    });
  });

  group('in other languages', () {
    test('Uzbek, whichever apostrophe is typed', () {
      _speak('uz');
      for (final q in ["qorong'i", 'qorong‘i', 'qorongi']) {
        expect(_find(q), contains('appearance.darkness_black'), reason: q);
      }
      expect(_find('parol'), contains('app_lock.app_lock'));
    });

    test('Russian, Turkish, Arabic, Cantonese', () {
      _speak('ru');
      expect(_find('субтитры'), contains('player.subtitle_style'));
      expect(_find('пароль'), contains('app_lock.app_lock'));
      _speak('tr');
      expect(_find('sifre'), contains('app_lock.app_lock'));
      expect(_find('ALTYAZI'), contains('player.subtitle_style'));
      _speak('ar');
      expect(_find('كلمة المرور'), contains('app_lock.app_lock'));
      _speak('yue');
      expect(_find('字幕'), contains('player.subtitle_style'));
    });

    test('English names still work', () {
      _speak('uz');
      expect(_find('autoplay'), contains('profile.auto_next_episode'));
    });
  });
}
