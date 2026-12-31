import 'dart:async';
import 'dart:ui' as ui;

import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/extensions/source_name.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/core/widgets/side_scroll.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/features/detail/presentation/widgets/not_here_card.dart';
import 'package:soplay/features/tracker/presentation/widgets/follow_bell.dart';
import 'package:soplay/features/detail/presentation/widgets/tracking_row.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/widgets/item_appear.dart';
import 'package:soplay/core/content/catalogue_logo.dart';
import 'package:soplay/features/profile/presentation/widgets/provider_quick_switch.dart'
    show ProviderLogo;
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/format/film_length.dart';
import 'package:soplay/core/system/app_dates.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/presentation/widgets/trailer_action.dart';
import 'package:soplay/core/widgets/tap_area.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';
import 'package:soplay/features/history/data/chapter_read.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/domain/entities/history_item.dart';
import 'package:soplay/features/detail/domain/entities/source_notice.dart';
import 'package:soplay/features/detail/domain/genre_page.dart';
import 'package:soplay/features/detail/domain/main_action.dart';
import 'package:soplay/features/detail/presentation/widgets/film_download_action.dart';
import 'package:soplay/features/detail/presentation/widgets/main_action_text.dart';
import 'package:soplay/features/detail/presentation/widgets/series_download_action.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_action.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_header_layout.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_row.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_synopsis.dart';
import 'package:soplay/features/recap/domain/recap.dart';
import 'package:soplay/features/recap/presentation/recap_sheet.dart';

class DetailContentHeader extends StatefulWidget {
  const DetailContentHeader({
    super.key,
    required this.detail,
    required this.onPrimaryAction,
    required this.playButtonKey,
    this.onDownload,
    this.preparingDownload,
    this.onCancelDownload,
    this.onBrowseEpisodes,
    this.via,
    this.resolvingSource = false,
    this.onChangeSource,
    this.onFindSource,
    this.onSave,
    this.miss,
    this.onRetrySearch,
    this.filedAs,
    this.aliases = const {},
    this.unplayable,
    this.run = const KnownRun(),
  });

  final DetailEntity detail;

  /// How far the title is known to go, for what the main button offers.
  final KnownRun run;
  final VoidCallback onPrimaryAction;
  final Key playButtonKey;

  /// The source a catalogue title was found on. Named under the button,
  /// because a Play that silently picked a source is a Play the viewer cannot
  /// question — and the pick is a guess, however good.
  final CatalogueLink? via;

  /// The search for that source is still running. See [DetailLoaded.resolving].
  final bool resolvingSource;
  final VoidCallback? onChangeSource;

  /// For a catalogue title with no source yet: opens the search.
  final VoidCallback? onFindSource;

  /// Opens the lists the title can be saved to.
  final VoidCallback? onSave;

  /// Why the finished search found no source.
  final CatalogueMiss? miss;

  /// Searches again. Offered when the sources did not answer.
  final VoidCallback? onRetrySearch;

  /// What a follow goes by, when it is not [detail] itself. See
  /// [DetailLoaded.filedAs].
  final DetailEntity? filedAs;

  /// The title's other addresses: it may be followed under one of them.
  final Set<String> aliases;

  /// The source has said this title cannot be played on it.
  ///
  /// Play is then replaced rather than disabled. A greyed button says "not
  /// now"; this situation is "not here, ever" — the source has moved the title
  /// into its own app or never had a player for it — and the only useful
  /// control is the one that goes looking elsewhere.
  final SourceNotice? unplayable;

  /// Queues the title for offline viewing, or opens the episode list when
  /// "which episodes" is a question only the user can answer.
  final VoidCallback? onDownload;

  /// A film's file is being looked for. See [FilmDownloadAction.preparing].
  final ValueListenable<bool>? preparingDownload;
  final VoidCallback? onCancelDownload;

  /// Opens the episode list: Play plays, so the list needs its own way in.
  final VoidCallback? onBrowseEpisodes;

  @override
  State<DetailContentHeader> createState() => _DetailContentHeaderState();
}

class _DetailContentHeaderState extends State<DetailContentHeader> {
  final HistoryService _history = getIt<HistoryService>();
  HistoryItem? _item;

  @override
  void initState() {
    super.initState();
    _history.revision.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(DetailContentHeader old) {
    super.didUpdateWidget(old);
    if (old.detail.contentUrl != widget.detail.contentUrl) {
      _item = _history.get(widget.detail.contentUrl);
    }
  }

  @override
  void dispose() {
    _history.revision.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    final item = _history.get(widget.detail.contentUrl);
    if (!mounted) return;
    setState(() => _item = item);
  }

  bool _showsEpisodes(HistoryItem? item) {
    final detail = widget.detail;
    if (widget.onBrowseEpisodes == null || widget.unplayable != null) {
      return false;
    }
    if (Catalogue.isId(detail.provider)) return false;
    return _hasEpisodes(item);
  }

  /// Some sources call a series a film; having watched an episode of it says
  /// otherwise.
  bool _hasEpisodes(HistoryItem? item) =>
      widget.detail.isSerial ||
      widget.detail.provider.opensReader ||
      item?.episodeNumber != null ||
      item?.episodeIndex != null;

  /// Nobody carrying what has yet to come out is no fault of the sources.
  String _missText(BuildContext context, CatalogueMiss miss) {
    final record = widget.detail.record;
    if (miss != CatalogueMiss.notCarried || !(record?.isUnreleased ?? false)) {
      return miss.messageKey.tr();
    }
    final day = record!.premiere;
    return day == null
        ? 'catalogue.miss_unreleased'.tr()
        : 'catalogue.miss_unreleased_on'.tr(
            args: [AppDates.short(context, day)],
          );
  }

  RecapRequest? _recapRequest(HistoryItem? item) {
    final detail = widget.detail;
    if (item == null || !detail.isSerial || detail.provider.opensReader) {
      return null;
    }
    final record = detail.record;
    final ids = record != null && !record.isManga;
    return RecapRequest.fromHistory(
      item,
      tmdbId: record == null ? detail.tmdbId : (ids ? record.tmdbId : null),
      anilistId: ids ? record.anilistId : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final recap = _recapRequest(item);
    final reader = widget.detail.provider.opensReader;
    final action = mainActionOf(
      item,
      reader: reader,
      read: item != null && chapterRead(item),
      run: widget.run,
    );
    final playable =
        !Catalogue.isId(widget.detail.provider) && widget.unplayable == null;
    final follows = widget.detail.isSerial || reader;
    final filed = widget.filedAs ?? widget.detail;
    final miss = widget.resolvingSource ? null : widget.miss;
    final film =
        !reader &&
        !_hasEpisodes(item) &&
        (playable || widget.resolvingSource) &&
        widget.unplayable == null;
    const sides = EdgeInsets.symmetric(horizontal: 16);
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 16),
      // Each block lands a beat after the one above it, top to bottom, so
      // the page assembles under the poster rather than appearing whole.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: sides,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ItemAppear(
                  index: 0,
                  child: _MetaLine(
                    detail: widget.detail,
                    ahead: film
                        ? action.left ??
                              filmLength(widget.detail.duration ?? '')
                        : null,
                  ),
                ),
                const SizedBox(height: 14),
                if (kStoreEdition && Catalogue.isId(widget.detail.provider))
                  ItemAppear(
                    index: 1,
                    child: widget.resolvingSource
                        ? _ReasonLine(text: 'edition.looking'.tr())
                        : NotHereCard(
                            detail: widget.detail,
                            onSave: widget.onSave ?? () {},
                          ),
                  )
                else if (Catalogue.isId(widget.detail.provider)) ...[
                  if (miss != null) ...[
                    _ReasonLine(
                      text: _missText(context, miss),
                      onRetry: miss == CatalogueMiss.sourcesUnreachable
                          ? widget.onRetrySearch
                          : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  // A catalogue title nothing installed carries. Not a Play that
                  // fails; the honest button is the one that goes and looks.
                  //
                  // While the search is still out it says so instead, and does
                  // nothing when tapped. The page renders the catalogue's record
                  // without waiting for the source, so this button is on screen
                  // before the answer is — and "Find a source" is a claim that the
                  // looking is finished and came back empty.
                  ItemAppear(
                    index: 1,
                    child: SizedBox(
                      width: detailButtonWidth(context),
                      height: kDetailMainHeight,
                      child: OutlinedButton.icon(
                        onPressed: widget.resolvingSource
                            ? null
                            : widget.onFindSource,
                        style: detailQuietButton(),
                        icon: widget.resolvingSource
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white70,
                                ),
                              )
                            : const Icon(
                                Icons.travel_explore_rounded,
                                size: 22,
                              ),
                        label: Text(
                          widget.resolvingSource
                              ? 'catalogue.finding_source'.tr()
                              : 'catalogue.find_source'.tr(),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ),
                ] else if (widget.unplayable != null)
                  ItemAppear(
                    index: 1,
                    child: _UnplayableRow(
                      notice: widget.unplayable!,
                      onFindSource: widget.onFindSource,
                    ),
                  )
                else
                  ItemAppear(
                    index: 1,
                    child: _MainActionCard(
                      action: action,
                      onTap: widget.onPrimaryAction,
                      playButtonKey: widget.playButtonKey,
                    ),
                  ),
                const SizedBox(height: 10),
                ItemAppear(
                  index: 2,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_showsEpisodes(item))
                        DetailAction(
                          icon: Icons.format_list_bulleted_rounded,
                          label: reader
                              ? 'detail.about_chapters'.tr()
                              : 'detail.about_episodes'.tr(),
                          onTap: widget.onBrowseEpisodes!,
                        ),
                      if (playable && widget.onDownload != null)
                        _hasEpisodes(item)
                            ? SeriesDownloadAction(
                                contentUrl: widget.detail.contentUrl,
                                onDownload: widget.onDownload!,
                              )
                            : FilmDownloadAction(
                                contentUrl: widget.detail.contentUrl,
                                onDownload: widget.onDownload!,
                                preparing: widget.preparingDownload,
                                onCancel: widget.onCancelDownload,
                              ),
                      if (playable && recap != null)
                        DetailAction(
                          icon: Icons.history_edu_rounded,
                          label: 'recap.action'.tr(),
                          onTap: () => RecapSheet.show(context, recap),
                        ),
                      // For things that keep coming. A film has nothing to be told
                      // about.
                      if (follows)
                        FollowAction(detail: filed, aliases: widget.aliases),
                      // Last, because it comes late: nothing moves aside for it.
                      TrailerAction(detail: widget.detail),
                    ],
                  ),
                ),
                if (follows)
                  NextAiringLine(detail: filed, aliases: widget.aliases),
                // Brings its own gap: it can turn out to have nothing to say.
                ItemAppear(
                  index: 3,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: kDetailTextWidth,
                    ),
                    child: DetailSynopsis(detail: widget.detail),
                  ),
                ),
              ],
            ),
          ),
          // From edge to edge: it scrolls, and a chip cut at the margin looked
          // broken rather than like there was more.
          if (widget.detail.genres.isNotEmpty) ...[
            const SizedBox(height: 12),
            ItemAppear(
              index: 4,
              child: _GenresRow(detail: widget.detail, via: widget.via),
            ),
          ],
          Padding(
            padding: sides,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.via != null) ...[
                  const SizedBox(height: 14),
                  ItemAppear(
                    index: 5,
                    child: _ViaRow(
                      via: widget.via!,
                      onChange: widget.onChangeSource,
                    ),
                  ),
                ],
                // Brings its own gap, so a page with nothing to track has no
                // blank band under the buttons.
                ItemAppear(
                  index: 6,
                  child: _DeferredTrackingRow(detail: widget.detail),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The main button, with how far in you already are.
class _MainActionCard extends StatelessWidget {
  const _MainActionCard({
    required this.action,
    required this.onTap,
    required this.playButtonKey,
  });

  final MainAction action;
  final VoidCallback onTap;
  final Key playButtonKey;

  @override
  Widget build(BuildContext context) {
    final caption = action.caption;
    return SizedBox(
      width: detailButtonWidth(context, wide: kDetailPlayWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            key: playButtonKey,
            width: double.infinity,
            height: kDetailMainHeight,
            child: ElevatedButton.icon(
              onPressed: onTap,
              style: detailMainButton(),
              icon: Icon(action.icon, size: action.reader ? 22 : 26),
              // Smaller rather than cut: the episode is at the end of it.
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  action.label,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ),
          // A bar is only honest when the player reported a duration; a
          // zero-length track would draw an empty rail that never moves.
          if (action.progress > 0) ...[
            const SizedBox(height: 9),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: action.progress,
                minHeight: 3,
                backgroundColor: AppColors.surfaceVariant,
                valueColor: AlwaysStoppedAnimation(AppColors.primary),
              ),
            ),
          ],
          if (caption.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              caption,
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({required this.detail, this.ahead});
  final DetailEntity detail;

  /// How much of a film is still to watch, when that is known.
  final Duration? ahead;

  @override
  Widget build(BuildContext context) {
    final score = detail.record?.score ?? detail.score;
    final duration = lengthText(detail.duration ?? '');
    final country = countryText(detail.country ?? '');
    final ahead = this.ahead;

    // Votes were parsed on every detail request and then dropped on the floor.
    // A ratio is what a viewer actually asks of them ("is this any good?"), and
    // a handful of votes cannot answer that, so a thin sample stays hidden.
    final votes = detail.likes + detail.dislikes;
    final rating = votes >= 5 ? (detail.likes * 100 / votes).round() : null;

    final parts = <Widget>[
      if (score != null && score > 0)
        _MetaText('\u2605 ${score.toStringAsFixed(1)}'),
      if (detail.year != null) _MetaText('${detail.year}'),
      if (duration.isNotEmpty) _MetaText(duration),
      if (ahead != null) _EndsAt(ahead: ahead),
      if (country.isNotEmpty) _MetaText(country),
      if (rating != null) _LikeRatio(percent: rating, votes: votes),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();

    // Wrap, not Row: a long country or runtime string overflowed the line on
    // narrow phones. Every part brings its dot along, and the dots that open a
    // line lie outside the clip.
    final start = Directionality.of(context) == ui.TextDirection.ltr ? -1 : 1;
    return ClipRect(
      child: Transform.translate(
        offset: Offset(start * _Dot.width, 0),
        child: Wrap(
          runSpacing: 4,
          children: [
            for (final part in parts)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _Dot(),
                  Flexible(child: part),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _MetaText extends StatelessWidget {
  const _MetaText(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: kDetailMetaStyle.copyWith(color: AppColors.textSecondary),
  );
}

/// When a film started now would be over, kept true while the page is open.
class _EndsAt extends StatefulWidget {
  const _EndsAt({required this.ahead});
  final Duration ahead;

  @override
  State<_EndsAt> createState() => _EndsAtState();
}

class _EndsAtState extends State<_EndsAt> {
  Timer? _minute;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  void _schedule() {
    _minute = Timer(Duration(seconds: 60 - DateTime.now().second), () {
      setState(_schedule);
    });
  }

  @override
  void dispose() {
    _minute?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = DateTime.now().add(widget.ahead);
    return _MetaText(
      'detail.ends_at'.tr(
        args: [
          MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(end),
            alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
          ),
        ],
      ),
    );
  }
}

/// How the crowd voted, as a share rather than two raw counters — with the
/// sample size beside it so a 100% from six people is not read as a verdict.
class _LikeRatio extends StatelessWidget {
  const _LikeRatio({required this.percent, required this.votes});

  final int percent;
  final int votes;

  @override
  Widget build(BuildContext context) {
    final positive = percent >= 60;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          positive ? Icons.thumb_up_rounded : Icons.thumb_down_rounded,
          size: 13,
          color: positive ? AppColors.rating : AppColors.textHint,
        ),
        const SizedBox(width: 5),
        Text(
          'detail.liked'.tr(args: ['$percent']),
          style: TextStyle(
            color: positive ? AppColors.rating : AppColors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(width: 5),
        Text(
          '($votes)',
          style: const TextStyle(
            color: AppColors.textHint,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot();

  static const double width = 20;

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: width,
      child: ExcludeSemantics(
        child: Text(
          '•',
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(color: AppColors.textHint, fontSize: 12),
        ),
      ),
    );
  }
}

class _GenresRow extends StatelessWidget {
  const _GenresRow({required this.detail, this.via});
  final DetailEntity detail;
  final CatalogueLink? via;

  @override
  Widget build(BuildContext context) {
    return SideScroll.chips(
      builder: (scroll) => SingleChildScrollView(
        controller: scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsetsDirectional.only(start: 16, end: 10),
        child: Row(
          children: detail.genres
              .take(8)
              .map(
                (g) => Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: _Chip(
                    label: genreText(g),
                    onTap: () {
                      final page = genrePage(
                        g,
                        provider: detail.provider,
                        catalogueId: detail.record == null
                            ? null
                            : via?.catalogueId ?? detail.provider,
                      );
                      if (page != null) context.push('/view-all', extra: page);
                    },
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // Material owns the fill so the ink lands on top of it; on the bare
    // Container the splash painted under an opaque chip and was invisible.
    return TapArea(
      child: Material(
        color: Colors.white.withValues(alpha: 0.08),
        shape: const StadiumBorder(),
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "TMDB › VidAPI · Change" — the hand-off, with both marks.
///
/// The catalogue's own logo and the source's own logo, so the line reads at
/// a glance without a word being read: this came from there, and it plays
/// from here. Change is the one control, because the pick is a guess.
///
/// When the pick is [CatalogueLink.approximate] it is a guess of a second,
/// worse kind, and it is caveated here rather than anywhere else because here
/// is where Play is decided. The light-novel shelf falls back to the manga
/// readers on an install with no novel source, and what a manga source carries
/// under a light novel's name is usually the adaptation — a different work
/// with the same title. Naming the source without that is telling somebody a
/// source was found for their novel when one was not.
class _ViaRow extends StatelessWidget {
  const _ViaRow({required this.via, this.onChange});

  final CatalogueLink via;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final catalogue = Catalogue.fromId(via.catalogueId);
    // Same shell as the tracker rows below Play — see [DetailRowShell] for
    // what the two used to disagree about and why it showed.
    return DetailRowShell(
      // The button brings the rest of the row's height with it.
      padding: const EdgeInsetsDirectional.fromSTEB(12, 3, 8, 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              if (catalogue != null) ...[
                CatalogueLogo(catalogue: catalogue, size: kDetailRowLogoSize),
                const SizedBox(width: 7),
                Text(
                  catalogue.labelKey.tr(),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: AppColors.textHint,
                  ),
                ),
              ],
              ProviderLogo(image: via.providerImage, size: kDetailRowLogoSize),
              const SizedBox(width: 10),
              // The name and the mark share one slot, so the mark stays
              // against the name it qualifies instead of drifting off to the
              // right, and a long name gives way to it rather than pushing it
              // off the line.
              DetailRowTitle(
                name: sourceName(via.providerId, saved: via.providerName),
                trailing: via.approximate
                    ? _GuessPill(
                        label: 'catalogue.approximate_source'.tr(),
                        spoken: 'catalogue.approximate_source_hint'.tr(),
                      )
                    : null,
              ),
              if (onChange != null) ...[
                const SizedBox(width: 8),
                // The same control the tracker rows end in. This was a bare
                // TextButton: accent words with no box, directly above two
                // rows that ended in filled pills.
                TapArea(
                  child: DetailRowAction(
                    label: 'catalogue.change_source'.tr(),
                    // Opens the alternate-source sheet, like the tracker rows
                    // open theirs.
                    onTap: onChange!,
                  ),
                ),
              ],
            ],
          ),
          // The whole sentence on screen, not hidden behind a long-press:
          // "Best guess" alone does not tell anybody WHICH work they are about
          // to open, and the choice in front of them is Play or Change.
          //
          // Silent to a screen reader because the pill above already speaks
          // this exact sentence as its label, and hearing it twice in a row is
          // worse than hearing it once.
          if (via.approximate) ...[
            const SizedBox(height: 2),
            ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 4, bottom: 5),
                child: Text(
                  'catalogue.approximate_source_hint'.tr(),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11.5,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A word and a mark, in a box — "❓ Best guess".
///
/// Deliberately the same shape as the pill the alternate-source sheet puts on
/// its uncertain rows: an icon AND a word, never a tint on its own, so the
/// mark survives a greyscale screenshot, a colour-blind reader and a screen
/// reader alike. It is a second copy rather than that one because that one is
/// private to its file; a third should be the one that moves them into
/// core/widgets.
class _GuessPill extends StatelessWidget {
  const _GuessPill({required this.label, required this.spoken});

  final String label;

  /// Said instead of [label], because two words are all the line has room for
  /// and they are not the part a reader needs.
  final String spoken;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: spoken,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white12,
          borderRadius: BorderRadius.circular(5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.help_outline_rounded,
              size: 11,
              color: Colors.white70,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What stands where Play stood, for a title this source will not play.
///
/// Deliberately the same shape as the catalogue's "Find a source" button above:
/// the two say the same thing — nothing here can play this, go and look — and a
/// second visual language for it would only make the page harder to read.
class _UnplayableRow extends StatelessWidget {
  const _UnplayableRow({required this.notice, this.onFindSource});

  final SourceNotice notice;
  final VoidCallback? onFindSource;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The reason, in the viewer's language, on the page itself — not only
        // in the sheet that announced it, which they have already dismissed by
        // the time they wonder where Play went.
        _ReasonLine(text: notice.messageKey.tr()),
        const SizedBox(height: 12),
        SizedBox(
          width: detailButtonWidth(context),
          height: kDetailMainHeight,
          child: OutlinedButton.icon(
            onPressed: onFindSource,
            style: detailQuietButton(),
            icon: const Icon(Icons.travel_explore_rounded, size: 22),
            label: Text(
              'detail.find_other_sources'.tr(),
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }
}

/// Why there is no Play, above the button that stands in for it.
class _ReasonLine extends StatelessWidget {
  const _ReasonLine({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: onRetry == null
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 1),
          child: Icon(
            Icons.info_outline_rounded,
            size: 16,
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.35,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textPrimary,
              minimumSize: const Size(44, 44),
            ),
            child: Text(
              'general.retry'.tr(),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
      ],
    );
  }
}

/// [TrackingRow], but not until the page has drawn once.
///
/// The row asks three services where this title stands — AniList, MAL and
/// Trakt — and each of those is a network round trip started from its own
/// `initState`. Mounted with the rest of the header, all three went out in the
/// same frame as the poster fetch, the `DetailGlow` decode and the detail
/// page's banner request, and on an account with trackers connected the hero
/// and the Similar grid visibly landed later than on an account with none.
///
/// The row is below the synopsis and the genres, which on a phone puts it off
/// the bottom of the screen — the hero alone is `(screenH * 0.55).clamp(320,
/// 440)` — so nothing is being hidden that was visible. Nothing is drawn in
/// its place either: the row renders nothing at all when there is nothing to
/// track, so an empty gap is already its resting state and a placeholder here
/// would be the only thing on the page that moves.
///
/// The delay follows `HeroTrailerPreview.startDelay`'s reasoning but is far
/// shorter: this is cheap enough that the only thing worth buying is the first
/// frame, not a glance-and-leave.
class _DeferredTrackingRow extends StatefulWidget {
  const _DeferredTrackingRow({required this.detail});

  final DetailEntity detail;

  /// How long after the first frame the lookups go out.
  static const Duration delay = Duration(milliseconds: 400);

  @override
  State<_DeferredTrackingRow> createState() => _DeferredTrackingRowState();
}

class _DeferredTrackingRowState extends State<_DeferredTrackingRow> {
  Timer? _timer;
  bool _mountRow = false;

  @override
  void initState() {
    super.initState();
    // Post-frame AND a timer: the callback is what guarantees the first frame
    // is already on screen, the timer is what keeps the three requests out of
    // the frames right after it, while the poster is still decoding.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _timer = Timer(_DeferredTrackingRow.delay, () {
        if (mounted) setState(() => _mountRow = true);
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _mountRow ? TrackingRow(detail: widget.detail) : const SizedBox.shrink();
}
