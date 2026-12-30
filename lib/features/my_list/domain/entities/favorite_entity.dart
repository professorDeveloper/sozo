import 'package:soplay/features/home/domain/entities/movie.dart';

class FavoriteEntity {
  final String provider;
  final String contentUrl;
  final String title;
  final String thumbnail;
  final String description;

  const FavoriteEntity({
    required this.provider,
    required this.contentUrl,
    required this.title,
    required this.thumbnail,
    this.description = '',
  });

  MovieEntity get preview => MovieEntity.brief(
    title: title,
    url: contentUrl,
    provider: provider,
    thumbnail: thumbnail,
  );
}
