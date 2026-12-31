import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/core/network/image_headers.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/detail/domain/entities/episode_entity.dart';
import 'package:soplay/features/detail/domain/entities/playback_entity.dart';
import 'package:soplay/features/detail/domain/entities/season_info.dart';
import 'package:soplay/features/detail/domain/history_episode.dart';
import 'package:soplay/features/detail/domain/run_seasons.dart';
import 'package:soplay/features/detail/domain/services/episode_row_title.dart';
import 'package:soplay/features/detail/domain/services/episode_window.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/presentation/widgets/episode_about_sheet.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/detail/presentation/widgets/season_sheet.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/home/domain/continue_watching.dart';

/// The episodes on the title page itself, opened at the one Play would start.
class DetailEpisodeStrip extends StatefulWidget {
  const DetailEpisodeStrip({
    super.key,
    required this.playback,
    required this.contentUrl,
    required this.provider,
    required this.onPlay,
    required this.onSeeAll,
    required this.current,
    this.seasons = const [],
    this.picture,
    this.poster,
  });

  /// Null while the source is still being asked.
  final PlaybackEntity? playback;
  final String contentUrl;
  final String provider;

  /// The number the main button is about. Asked again as history moves on.
  final int? Function() current;
  final List<SeasonInfo> seasons;

  /// For an episode with no picture of its own, among ones that have.
  final String? picture;
  final String? poster;

  final ValueChanged<EpisodeEntity> onPlay;

  /// With the season on screen, when the run has several.
  final ValueChanged<int?> onSeeAll;

  @override
  State<DetailEpisodeStrip> createState() => _DetailEpisodeStripState();
}

class _DetailEpisodeStripState extends State<DetailEpisodeStrip> {
  static const double _gap = 12;

  final HistoryService _history = getIt<HistoryService>();
  ScrollController? _scroll;

  /// Picked by hand, until the viewer moves on to another episode.
  int? _picked;

  /// The block of a long run holding the current episode, when the first one
  /// does not.
  List<EpisodeEntity>? _near;
  int? _asked;

  late int? _current = widget.current();
  Set<int> _watched = const {};
  Map<int, HistoryItem> _rows = const {};

  List<EpisodeEntity> get _run =>
      _near ?? widget.playback?.episodes ?? const <EpisodeEntity>[];

  int? get _season => _picked ?? openSeason(_run, _current);

  List<EpisodeEntity> get _shown {
    final season = _season;
    return season == null
        ? _run
        : [
            for (final e in _run)
              if (e.season == season) e,
          ];
  }

  @override
  void initState() {
    super.initState();
    _history.revision.addListener(_onHistory);
    _read();
    unawaited(_reach());
  }

  @override
  void didUpdateWidget(DetailEpisodeStrip old) {
    super.didUpdateWidget(old);
    if (old.contentUrl != widget.contentUrl ||
        old.provider != widget.provider) {
      _near = null;
      _picked = null;
    }
    final again = !identical(old.playback, widget.playback);
    if (again) _asked = null;
    _update(again: again);
    // The scroll position may be from the list before this one.
    if (old.playback == null && again) _follow(animate: false);
  }

  void _update({bool again = false}) {
    final was = _current;
    _current = widget.current();
    _read();
    final moved = was != _current;
    if (moved) _picked = null;
    if (moved || again) unawaited(_reach(again: again));
    if (moved) _follow(animate: true);
  }

  @override
  void dispose() {
    _history.revision.removeListener(_onHistory);
    _scroll?.dispose();
    super.dispose();
  }

  void _onHistory() {
    if (mounted) setState(_update);
  }

  void _read() {
    final run = _run;
    if (run.isEmpty) return;
    _watched = getIt<WatchedEpisodes>().of(
      widget.provider,
      widget.contentUrl,
      among: run,
    );
    final places = HistoryEpisodes(run);
    _rows = {
      for (final row in _history.getAll().reversed)
        if (row.contentUrl == widget.contentUrl)
          if (places.of(row) case final EpisodeEntity e) e.episode: row,
    };
  }

  /// Loads the part of a long run the viewer is in. One that is on screen
  /// stays there until it has been asked for [again].
  Future<void> _reach({bool again = false}) async {
    final playback = widget.playback;
    final current = _current;
    if (playback == null || current == null) return;
    bool holds(List<EpisodeEntity> run) => run.any((e) => e.episode == current);
    if (playback.episodes.length >= playback.total ||
        holds(playback.episodes)) {
      _asked = null;
      if (_near == null) return;
      _near = null;
      _read();
      return;
    }
    final here = holds(_near ?? const []);
    if (here && !again) {
      _asked = null;
      return;
    }
    if (_asked == current) return;
    _asked = current;
    final found = await episodesAround(
      current,
      playback,
      source: getIt<GetEpisodesUseCase>(),
      contentUrl: widget.contentUrl,
      provider: widget.provider,
    );
    if (found == null || !mounted || _asked != current) return;
    if (!identical(playback, widget.playback)) return;
    setState(() {
      _near = found;
      _read();
    });
    if (!here) _follow(animate: false);
  }

  _Measures _measures(BuildContext context) => _Measures(
    pictured: _run.any((e) => e.image?.isNotEmpty ?? false),
    wide: SozoWidth.of(context).isAtLeastMedium,
    text: MediaQuery.textScalerOf(context),
  );

  /// Where the current episode is the first card, or as near as the end of the
  /// list lets it be.
  double _offsetOfCurrent(BuildContext context) {
    final shown = _shown;
    final current = _current;
    var index = shown.indexWhere((e) => e.episode == current);
    if (index < 0) {
      index = shown.indexWhere((e) => !_watched.contains(e.episode));
    }
    if (index <= 0) return 0;
    final step = _measures(context).width + _gap;
    final end =
        shown.length * step - _gap + 32 - MediaQuery.sizeOf(context).width;
    return math.min(index * step, math.max(0, end));
  }

  void _follow({required bool animate}) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final scroll = _scroll;
        if (!mounted || scroll == null || !scroll.hasClients) return;
        final to = _offsetOfCurrent(context);
        if (animate && !MediaQuery.disableAnimationsOf(context)) {
          unawaited(
            scroll.animateTo(
              to,
              duration: const Duration(milliseconds: 320),
              curve: Curves.easeOutCubic,
            ),
          );
        } else {
          scroll.jumpTo(to);
        }
      });

  Future<void> _pickSeason(List<RunSeason> seasons) async {
    final picked = await showSeasonSheet(
      context,
      seasons: seasons,
      selected: _season,
      poster: widget.poster,
    );
    if (picked == null || !mounted || picked == _season) return;
    setState(() => _picked = picked);
    _follow(animate: false);
  }

  void _about(EpisodeEntity episode) {
    if (episode.overview?.trim().isEmpty ?? true) return;
    unawaited(
      showEpisodeAbout(
        context,
        episode: episode,
        heading: _EpisodeCard.nameOf(episode),
        headers: widget.playback?.headers ?? const {},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final waiting = widget.playback == null;
    final shown = _shown;
    if (!waiting && shown.isEmpty) return const SizedBox.shrink();
    final measures = waiting
        ? _Measures(
            pictured: true,
            wide: SozoWidth.of(context).isAtLeastMedium,
            text: MediaQuery.textScalerOf(context),
          )
        : _measures(context);
    final seasons = runSeasons(_run, watched: _watched, known: widget.seasons);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Heading(
            season: seasons.isEmpty ? null : _season,
            onSeason: () => _pickSeason(seasons),
            onSeeAll: waiting
                ? null
                : () => widget.onSeeAll(seasons.isEmpty ? null : _season),
          ),
          SizedBox(
            height: measures.height,
            child: waiting
                ? _Waiting(measures: measures)
                : SideScroll(
                    controller: _scroll ??= ScrollController(
                      initialScrollOffset: _offsetOfCurrent(context),
                    ),
                    builder: (scroll) => ListView.separated(
                      controller: scroll,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: shown.length,
                      separatorBuilder: (_, _) => const SizedBox(width: _gap),
                      itemBuilder: (context, i) {
                        final episode = shown[i];
                        final row = _rows[episode.episode];
                        final begun =
                            row != null && row.positionMs > 0 && !isOver(row);
                        return _EpisodeCard(
                          episode: episode,
                          measures: measures,
                          current: episode.episode == _current,
                          watched: !begun && _watched.contains(episode.episode),
                          progress: begun ? row.progress : 0,
                          fallback: widget.picture,
                          headers: widget.playback!.headers,
                          onTap: () => widget.onPlay(episode),
                          onAbout: episode.overview?.trim().isEmpty ?? true
                              ? null
                              : () => _about(episode),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// One size for every card of a strip, and the height they need together.
class _Measures {
  _Measures({
    required this.pictured,
    required bool wide,
    required TextScaler text,
  }) : width = pictured ? (wide ? 232 : 196) : (wide ? 190 : 164),
       _title = (text.scale(13.5) * 1.3).ceilToDouble(),
       _meta = (text.scale(11.5) * 1.35).ceilToDouble();

  final bool pictured;
  final double width;
  final double _title;
  final double _meta;

  double get picture => width * 9 / 16;
  double get height =>
      pictured ? picture + 8 + _title + 2 + _meta : 26 + _title + 2 + _meta;
}

class _Heading extends StatelessWidget {
  const _Heading({
    required this.season,
    required this.onSeason,
    required this.onSeeAll,
  });

  final int? season;
  final VoidCallback onSeason;
  final VoidCallback? onSeeAll;

  static const TextStyle _style = TextStyle(
    color: AppColors.textPrimary,
    fontSize: 16,
    fontWeight: FontWeight.w800,
  );

  @override
  Widget build(BuildContext context) {
    final season = this.season;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16, end: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(
          children: [
            Expanded(
              child: season == null
                  ? Text(
                      'detail.about_episodes'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _style,
                    )
                  : Align(
                      alignment: AlignmentDirectional.centerStart,
                      heightFactor: 1,
                      child: InkWell(
                        mouseCursor: clickCursor,
                        onTap: onSeason,
                        borderRadius: BorderRadius.circular(12),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 44),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                // The number is at the end of it.
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    seasonName(season),
                                    maxLines: 1,
                                    style: _style,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.expand_more_rounded,
                                color: AppColors.textSecondary,
                                size: 22,
                              ),
                              const SizedBox(width: 4),
                            ],
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(width: 8),
            if (onSeeAll != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width / 2,
                ),
                child: TextButton(
                  onPressed: onSeeAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    minimumSize: const Size(44, 44),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: Text(
                    'general.see_all'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeCard extends StatelessWidget {
  const _EpisodeCard({
    required this.episode,
    required this.measures,
    required this.current,
    required this.watched,
    required this.progress,
    required this.fallback,
    required this.headers,
    required this.onTap,
    required this.onAbout,
  });

  final EpisodeEntity episode;
  final _Measures measures;
  final bool current;
  final bool watched;
  final double progress;
  final String? fallback;
  final Map<String, String> headers;
  final VoidCallback onTap;
  final VoidCallback? onAbout;

  static String nameOf(EpisodeEntity episode) {
    final number = '${episode.numberInSeason ?? episode.episode}';
    final title = episodeRowTitle(episode, shown: number);
    return title.isEmpty
        ? 'detail.episode_n'.tr(args: [number])
        : '$number. $title';
  }

  String _facts(BuildContext context) => [
    if (episode.runtime?.trim().isNotEmpty ?? false)
      lengthText(episode.runtime!),
    if (episode.airdate?.trim().isNotEmpty ?? false)
      airDateText(context, episode.airdate!),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final name = nameOf(episode);
    final facts = _facts(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: watched ? AppColors.textSecondary : AppColors.textPrimary,
            fontSize: 13.5,
            height: 1.3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          current && facts.isEmpty
              ? (progress > 0 ? 'detail.continue_watching' : 'detail.play').tr()
              : facts,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: AppColors.textHint,
            fontSize: 11.5,
            height: 1.35,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );

    return Semantics(
      label: [
        if (episode.season != null) episodePlaceText(episode.numberLabel),
        name,
        if (watched) 'detail.watched'.tr(),
      ].join(', '),
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      onLongPress: onAbout,
      child: HoverTap(
        onTap: onTap,
        onLongPress: onAbout,
        onSecondaryTap: onAbout,
        borderRadius: 14,
        child: SizedBox(
          width: measures.width,
          child: measures.pictured
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Picture(
                      image: episode.image,
                      fallback: fallback,
                      headers: headers,
                      width: measures.width,
                      height: measures.picture,
                      current: current,
                      watched: watched,
                      progress: progress,
                    ),
                    const SizedBox(height: 8),
                    text,
                  ],
                )
              : DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(
                      alpha: current ? 0.12 : 0.06,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        Expanded(child: text),
                        if (watched)
                          const Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: AppColors.textHint,
                          )
                        else if (current)
                          const Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: AppColors.textPrimary,
                          ),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.image,
    required this.fallback,
    required this.headers,
    required this.width,
    required this.height,
    required this.current,
    required this.watched,
    required this.progress,
  });

  final String? image;
  final String? fallback;
  final Map<String, String> headers;
  final double width;
  final double height;
  final bool current;
  final bool watched;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final own = image?.isNotEmpty ?? false;
    final url = own ? image : fallback;
    final plain = ColoredBox(color: AppColors.surfaceVariant);
    return SizedBox(
      width: width,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (url == null || url.isEmpty)
              plain
            else
              CachedNetworkImage(
                imageUrl: url,
                httpHeaders: own && headers.isNotEmpty
                    ? headers
                    : posterImageHeaders(url),
                fit: BoxFit.cover,
                memCacheWidth: (width * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                fadeInDuration: const Duration(milliseconds: 240),
                placeholder: (_, _) => plain,
                errorWidget: (_, _, _) => plain,
              ),
            if (watched || !own)
              ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
            if (current)
              Center(
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.black,
                    size: 26,
                  ),
                ),
              ),
            if (watched)
              const PositionedDirectional(
                top: 8,
                end: 8,
                child: Icon(
                  Icons.check_circle_rounded,
                  size: 18,
                  color: Colors.white,
                ),
              ),
            if (progress > 0)
              Align(
                alignment: Alignment.bottomCenter,
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 3,
                  backgroundColor: Colors.white.withValues(alpha: 0.3),
                  valueColor: AlwaysStoppedAnimation(AppColors.primary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Still, not shimmering: the list is usually here within a second.
class _Waiting extends StatelessWidget {
  const _Waiting({required this.measures});

  final _Measures measures;

  Widget _bar(double width, double height, double radius) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(radius),
    ),
    child: SizedBox(width: width, height: height),
  );

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: 8,
      separatorBuilder: (_, _) =>
          const SizedBox(width: _DetailEpisodeStripState._gap),
      itemBuilder: (_, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _bar(measures.width, measures.picture, 14),
          const SizedBox(height: 12),
          _bar(measures.width * 0.6, 10, 5),
        ],
      ),
    ),
  );
}
