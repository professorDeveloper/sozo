import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/my_list/presentation/widgets/favorite_card.dart';
import 'package:soplay/features/profile/domain/entities/provider_entity.dart';

ProviderEntity _source(String id, String name) => ProviderEntity(
  id: id,
  name: name,
  image: '',
  url: '',
  description: '',
  domains: const [],
);

void _speak(String language) => Localization.load(
  Locale(language),
  translations: Translations(
    jsonDecode(File('assets/translations/$language.json').readAsStringSync())
        as Map<String, dynamic>,
  ),
);

void main() {
  setUp(() {
    _speak('en');
    SourceNames.shared = SourceNames();
  });
  tearDown(Hive.close);

  test('a source goes by its name today, whatever was saved', () {
    SourceNames.shared.take([_source('vidapi', 'VixSrc')]);
    expect(sourceName('vidapi'), 'VixSrc');
    expect(sourceName('vidapi', saved: 'VidAPI'), 'VixSrc');
  });

  test('a name that is spelled like its id is still a name', () {
    SourceNames.shared.take([_source('anilibria', 'anilibria')]);
    expect(sourceName('anilibria', saved: 'Old'), 'anilibria');
  });

  test('a source that is gone keeps the name it was saved under', () {
    SourceNames.shared.take(const []);
    expect(sourceName('vidapi', saved: 'VidAPI'), 'VidAPI');
    expect(sourceName('cs:moviebox', saved: 'cs:moviebox'), 'Moviebox');
  });

  test('a source that is gone is never shown as its id', () {
    SourceNames.shared.take(const []);
    expect(sourceName('vidapi'), 'Vidapi');
    expect(sourceName('cs:moviebox'), 'Moviebox');
    expect(sourceName('zx-asilmedia'), 'Asilmedia');
    for (final id in const [
      'an:5863960412345678901',
      'mt:42',
      '64f1c0de64f1c0de64f1c0de',
      'an:https://example.com/index.json',
    ]) {
      expect(sourceName(id), 'Removed source', reason: id);
    }
    _speak('uz');
    expect(sourceName('mt:42'), 'Olib tashlangan manba');
  });

  test('nothing is called removed before the sources are listed', () {
    expect(sourceName('mt:42'), '');
    expect(sourceName('mt:42', saved: 'MangaDex'), 'MangaDex');
  });

  test('a library, an addon and a catalogue say what they are', () {
    expect(sourceName('jf:9b2f'), 'Jellyfin');
    expect(sourceName('st:9b2f'), 'Stremio');
    expect(sourceName('ia:movies'), 'Internet Archive');
    expect(sourceName('cat:anilist'), 'AniList');
  });

  test('the names of the last run stand in until the list comes', () async {
    final box = await Hive.openBox(
      AppConstants.settingsBox,
      bytes: Uint8List(0),
    );
    await box.put(
      AppConstants.cachedProvidersKey,
      jsonEncode([
        {'id': 'vidapi', 'name': 'VixSrc'},
      ]),
    );
    expect(sourceName('vidapi'), 'VixSrc');
    SourceNames.shared.take([_source('vidapi', 'VixSrc 2')]);
    expect(sourceName('vidapi'), 'VixSrc 2');
  });

  test('a list without the backend takes no name away', () async {
    final box = await Hive.openBox(
      AppConstants.settingsBox,
      bytes: Uint8List(0),
    );
    await box.put(
      AppConstants.cachedProvidersKey,
      jsonEncode([
        {'id': 'vidapi', 'name': 'VixSrc'},
      ]),
    );
    final plugin = _source('mt:42', 'MangaDex');
    SourceNames.shared.take([plugin], offline: true);
    expect(sourceName('vidapi', saved: 'VidAPI'), 'VixSrc');
    expect(sourceName('mt:42'), 'MangaDex');
    SourceNames.shared.take([plugin, _source('vidapi', 'VixSrc 2')]);
    SourceNames.shared.take([plugin], offline: true);
    expect(sourceName('vidapi'), 'VixSrc 2');
    SourceNames.shared.take([plugin]);
    expect(sourceName('vidapi', saved: 'VidAPI'), 'VidAPI');
  });

  testWidgets('a card in My List takes the name when it comes', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 120,
            height: 260,
            child: FavoriteCard(
              item: const FavoriteEntity(
                provider: 'mt:42',
                contentUrl: 'u',
                title: 'Film',
                thumbnail: '',
              ),
              onTap: () {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('mt:42'), findsNothing);
    SourceNames.shared.take([_source('mt:42', 'MangaDex')]);
    await tester.pump();
    expect(find.text('MangaDex'), findsOneWidget);
  });
}
