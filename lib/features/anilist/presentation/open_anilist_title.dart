import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/features/detail/domain/entities/detail_args.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';

/// Opens AniList's own entry as a catalogue title.
void openAnilistTitle(
  BuildContext context, {
  required int id,
  required String title,
  required String? type,
  String? format,
  String? cover,
  int? year,
}) {
  final catalogue = type != 'MANGA'
      ? Catalogue.anilist
      : format == 'NOVEL'
      ? Catalogue.anilistNovel
      : Catalogue.anilistManga;
  final url = 'https://anilist.co/${type == 'MANGA' ? 'manga' : 'anime'}/$id';
  context.push(
    '/detail',
    extra: DetailArgs(
      contentUrl: url,
      provider: catalogue.id,
      preview: MovieEntity.brief(
        title: title,
        url: url,
        provider: catalogue.id,
        thumbnail: cover,
        year: year,
      ),
    ),
  );
}
