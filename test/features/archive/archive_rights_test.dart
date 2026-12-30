import 'package:flutter_test/flutter_test.dart';
import 'package:soplay/features/archive/domain/archive_item.dart';
import 'package:soplay/features/archive/domain/archive_rights.dart';

import 'archive_fakes.dart';

const _publicDomain = 'http://creativecommons.org/licenses/publicdomain/';

ArchiveItem _film({
  String identifier = 'some_film',
  String title = 'Some Film',
  Object? year = '1947',
  String? date,
  String? licence = _publicDomain,
  Object? collection = const ['feature_films', 'moviesandfilms'],
  String publicdate = '2007-04-23 23:34:45',
  Object? subject,
  Object? restricted,
  String mediatype = 'movies',
}) => ArchiveItem({
  'identifier': identifier,
  'title': title,
  'mediatype': mediatype,
  'year': ?year,
  'date': ?date,
  'licenseurl': ?licence,
  'collection': ?collection,
  'publicdate': publicdate,
  'subject': ?subject,
  'access-restricted-item': ?restricted,
});

void main() {
  final rights = ArchiveRights(now: () => today);

  test('a film nobody renewed, taken in by a curator long ago, is shown', () {
    expect(rights.allows(_film()), isTrue);
  });

  test('a licence is needed, and an open one', () {
    expect(rights.allows(_film(licence: null)), isFalse);
    expect(rights.allows(_film(licence: '')), isFalse);
    expect(
      rights.allows(_film(licence: 'https://example.com/all-rights')),
      isFalse,
    );
    const by = 'https://creativecommons.org/licenses/by-nc-sa/3.0/';
    expect(rights.allows(_film(year: '1919', licence: by)), isFalse);
  });

  test('a licence alone is not enough', () {
    expect(rights.allows(_film(collection: 'opensource_movies')), isFalse);
    expect(rights.allows(_film(collection: null)), isFalse);
    expect(rights.allows(_film(mediatype: 'texts')), isFalse);
  });

  test('a recent film marked public domain is not believed', () {
    expect(rights.allows(_film(year: '2019')), isFalse);
    expect(rights.allows(_film(year: '1964')), isFalse);
    expect(rights.allows(_film(year: null)), isFalse);
  });

  test('the latest year that an upload names is the one that counts', () {
    expect(rights.allows(_film(year: '1936', date: '1998-01-01')), isFalse);
    expect(rights.allows(_film(year: ['1936', '1977'])), isFalse);
  });

  test('an upload from the years of false claims is not shown', () {
    expect(rights.allows(_film(publicdate: '2019-02-01 10:00:00')), isFalse);
    expect(rights.allows(itemOf(fixture('titled_chapters'))), isFalse);
  });

  test('Creative Commons covers an old film only while it is free anyway', () {
    const by = 'https://creativecommons.org/licenses/by/3.0/';
    expect(rights.allows(_film(year: '1925', licence: by)), isTrue);
    expect(rights.allows(_film(year: '1950', licence: by)), isFalse);
  });

  test('the line of 95 years moves with the calendar', () {
    expect(ArchiveRights(now: () => DateTime(2026)).lastFreeYear, 1930);
    expect(ArchiveRights(now: () => DateTime(2030)).lastFreeYear, 1934);
  });

  test('restricted items are left out in every shape the field has', () {
    for (final v in [
      'true',
      true,
      ['true'],
    ]) {
      expect(rights.allows(_film(restricted: v)), isFalse, reason: '$v');
    }
    expect(rights.allows(_film(restricted: 'false')), isTrue);
  });

  test('adult, racist and reworked films are left out', () {
    expect(rights.allows(_film(subject: ['drama', 'nudist'])), isFalse);
    expect(rights.allows(_film(subject: 'Sexploitation; drama')), isFalse);
    expect(rights.allows(_film(title: 'Reefer Madness')), isFalse);
    expect(rights.allows(_film(title: 'The Birth of a Nation')), isFalse);
    expect(rights.allows(_film(title: 'Metropolis (colorized)')), isFalse);
    expect(rights.allows(_film(title: 'Essex Street')), isTrue);
  });

  test('a studio or foreign film that is still claimed is left out', () {
    expect(rights.allows(_film(title: "It's a Wonderful Life")), isFalse);
    expect(rights.allows(_film(title: 'The Lady Vanishes (1938)')), isFalse);
    expect(
      rights.allows(_film(title: 'There Goes the Bride', year: '1932')),
      isFalse,
    );
  });

  test('a name is known by however it is written', () {
    for (final title in [
      'blondeinbondage',
      'Maniac 1947',
      'Niemandsland -- Hell on Earth',
      'Extra!! Scoop! - First Actual Pictures - Assassination,  1934/10/17',
    ]) {
      expect(rights.allows(_film(title: title)), isFalse, reason: title);
    }
    expect(rights.allows(_film(title: 'The Hole in the Wall')), isTrue);
  });

  test('newer films pass only by name', () {
    expect(rights.allows(itemOf(fixture('disc'))), isTrue);
    expect(rights.allows(itemOf(fixture('subtitles'))), isTrue);
    expect(rights.allows(itemOf(fixture('qualities'))), isTrue);
    expect(
      rights.allows(
        _film(
          identifier: 'Sintel',
          year: '2010',
          licence: null,
          collection: 'open-film-trust',
        ),
      ),
      isFalse,
      reason: 'the licence went away',
    );
  });

  test('real old uploads pass', () {
    expect(rights.allows(itemOf(fixture('serial'))), isTrue);
    expect(rights.allows(itemOf(fixture('prelinger'))), isTrue);
  });

  test('the query asks for what the rule allows', () {
    final q = rights.query('subject:western');
    expect(q, contains('mediatype:movies'));
    expect(q, contains('format:(*MPEG4* OR *264*)'));
    expect(q, contains('publicdate:[1996-01-01 TO 2012-12-31]'));
    expect(q, contains('year:[1870 TO 1930]'));
    expect(q, contains('year:[1931 TO 1963]'));
    expect(q, contains('"feature_films"'));
    expect(q, contains('NOT access-restricted-item:true'));
    expect(q, endsWith(' AND (subject:western)'));
  });
}
