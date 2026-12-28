import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/season/new_year.dart';
import 'package:soplay/features/home/domain/entities/movie.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/presentation/widgets/home_movie_section.dart';

/// New Year films, for as long as [NewYear.inSeason] says. Draws nothing
/// otherwise, nor when the server has no such list.
class HomeNewYearSection extends StatefulWidget {
  const HomeNewYearSection({super.key, this.clock = DateTime.now});

  final DateTime Function() clock;

  static const String slug = 'tmdb:new-year';

  @override
  State<HomeNewYearSection> createState() => _HomeNewYearSectionState();
}

class _HomeNewYearSectionState extends State<HomeNewYearSection> {
  static const Duration _ttl = Duration(hours: 6);

  /// Kept across a scroll away and back, which drops this state.
  static ({DateTime at, List<MovieEntity> items})? _kept;

  List<MovieEntity> _items = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final now = widget.clock();
    if (!NewYear.inSeason(now)) return;
    final kept = _kept;
    if (kept != null && now.difference(kept.at).abs() < _ttl) {
      _items = kept.items;
      return;
    }
    final result = await getIt<HomeRepository>().loadViewAll(
      key: 'catalogue-genre',
      slug: HomeNewYearSection.slug,
    );
    final items = result.getOrNull()?.items ?? const <MovieEntity>[];
    if (items.isEmpty) return;
    _kept = (at: now, items: items);
    if (mounted) setState(() => _items = items);
  }

  @override
  Widget build(BuildContext context) => _items.isEmpty
      ? const SizedBox.shrink()
      : MovieSection(
          title: 'home.new_year_films'.tr(),
          movies: _items,
          type: 'catalogue-genre',
          slug: HomeNewYearSection.slug,
        );
}
