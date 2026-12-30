import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/home/domain/entities/view_all.dart';
import 'package:soplay/features/search/domain/entities/genre_entity.dart';
import 'package:soplay/features/search/presentation/widgets/genre_tile.dart';

/// A genre in Home's rail: the same card as on the search tab, smaller.
class GenreCard extends StatelessWidget {
  const GenreCard({super.key, required this.genre});

  final GenreEntity genre;

  static double get height => isDesktopPlatform ? 88 : 76;

  @override
  Widget build(BuildContext context) {
    final label = genreText(genre.label);
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: isDesktopPlatform ? 6 : 4),
      child: SizedBox(
        width: isDesktopPlatform ? 184 : 150,
        height: height,
        child: GenreTile(
          label: label,
          genre: genre.label,
          image: genre.image,
          labelSize: 14,
          onTap: () => context.push(
            '/view-all',
            extra: ViewAllEntity(type: 'genre', slug: genre.slug, name: label),
          ),
        ),
      ),
    );
  }
}
