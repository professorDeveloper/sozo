import 'package:flutter_test/flutter_test.dart';

import 'package:soplay/core/content/content_mode.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/detail/data/title_relations.dart';

AnilistRelation _relation(
  String type, {
  String kind = 'ANIME',
  String format = 'TV',
  String? status,
  bool nextFilm = false,
}) => AnilistRelation(
  id: 1,
  relationType: type,
  title: '$type $kind $format',
  type: nextFilm ? null : kind,
  format: format,
  status: status,
  isNextFilm: nextFilm,
);

void main() {
  test('a sequel in the form the page is in', () {
    final all = [
      _relation('PREQUEL'),
      _relation('SEQUEL', kind: 'MANGA', format: 'NOVEL'),
      _relation('SEQUEL', kind: 'MANGA', format: 'MANGA'),
      _relation('SEQUEL'),
    ];
    expect(sequelIn(all, ContentMode.video), all[3]);
    expect(sequelIn(all, ContentMode.manga), all[2]);
    expect(sequelIn(all, ContentMode.novel), all[1]);
  });

  test('one that is not out yet is not something to go on to', () {
    final soon = _relation('SEQUEL', status: 'NOT_YET_RELEASED');
    expect(sequelIn([soon], ContentMode.video), isNull);
  });

  test('the next film of a collection, and never a mere recommendation', () {
    final next = _relation('TMDB_COLLECTION', nextFilm: true);
    expect(
      sequelIn([
        _relation('TMDB_COLLECTION'),
        next,
        _relation('TMDB_RECOMMENDED'),
      ], ContentMode.video),
      next,
    );
    expect(
      sequelIn([_relation('TMDB_RECOMMENDED')], ContentMode.video),
      isNull,
    );
  });
}
