// What the settings search offers in the App Store edition.
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/profile/presentation/settings_index.dart';

/// A phone on which everything the full app can do is possible.
SettingsScope _phone({required bool store}) => SettingsScope(
  ios: true,
  signedIn: true,
  managesProfiles: true,
  controlsStyle: true,
  hostsExtensions: true,
  mangayomi: true,
  jsSources: true,
  sourceDns: true,
  store: store,
);

/// Everything one can reach, by name.
Set<String> _all(SettingsScope scope) => {
  for (final place in settingsPlaces)
    if (place.shown(scope)) ...{
      place.title,
      for (final entry in place.entries)
        if (entry.shown(scope)) entry.title,
    },
};

void main() {
  setUp(() {
    Localization.load(
      const Locale('en'),
      translations: Translations(
        jsonDecode(File('assets/translations/en.json').readAsStringSync())
            as Map<String, dynamic>,
      ),
    );
  });

  List<String> find(String query, {required bool store}) => [
    for (final hit in searchSettings(query, _phone(store: store))) hit.title,
  ];

  test('words for what is not there find nothing', () {
    for (final word in [
      'extension',
      'repository',
      'cloudstream',
      'aniyomi',
      'mangayomi',
      'stremio',
      'torrent',
      'discord',
      'telegram',
      'github',
      '18+',
      'pause between',
    ]) {
      expect(find(word, store: true), isEmpty, reason: word);
    }
    for (final word in [
      'extension',
      'discord',
      'telegram',
      '18+',
      'pause between',
    ]) {
      expect(find(word, store: false), isNotEmpty, reason: word);
    }
  });

  test('the rest is still found', () {
    for (final word in [
      'jellyfin',
      'speed',
      'password',
      'blocked',
      'privacy',
      'support',
      'language',
      'anilist',
    ]) {
      expect(find(word, store: true), isNotEmpty, reason: word);
    }
  });

  test('nothing is in this edition that the full app does not have', () {
    final store = _all(_phone(store: true));
    final full = _all(_phone(store: false));
    expect(store.difference(full), isEmpty);
    expect(full.difference(store), isNotEmpty);
  });
}
