import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/system/app_dates.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_empty_state.dart';
import 'package:soplay/features/detail/presentation/widgets/fact_text.dart';
import 'package:soplay/core/widgets/flip_clock.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';

/// What the catalogue knows and a source does not, as its own tab.
///
/// It was a grid under the Play button and filled the page before the tabs
/// were reached; a title's record is worth a tab of its own, and only a
/// title that came with a record gets one. Studio, what it was adapted
/// from, how many episodes, where it ranks, its status — each in its own
/// cell, so the eye can find one without reading the others.
///
/// ## Why the cells are not all the same
///
/// They were: eight identical grey boxes, each an uppercase letter-spaced grey
/// label over a value. Nothing distinguished the studio from the rank from the
/// status, so finding one meant reading all of them, and the tab read as a
/// column of the same card repeated. Two things now carry meaning without
/// inventing any data. Each fact gets the icon of the KIND of thing it is, so
/// it can be found by shape. And status is the one fact with a state rather
/// than a value — airing, finished, cancelled — so it is coloured by that
/// state, which is the whole of what somebody opening this tab wants to know.
class DetailAboutTab extends StatelessWidget {
  const DetailAboutTab({super.key, required this.record});

  final RecordInfo record;

  /// The kind of thing each fact is, as a glyph. Keyed on the label key, which
  /// is the only stable identity a [RecordFact] has — the text is translated
  /// and the value is free-form.
  static const Map<String, IconData> _icons = {
    'detail.about_studio': Icons.apartment_rounded,
    'detail.about_author': Icons.person_rounded,
    'detail.about_source': Icons.menu_book_rounded,
    'detail.about_episodes': Icons.playlist_play_rounded,
    'detail.about_chapters': Icons.article_rounded,
    'detail.about_volumes': Icons.collections_bookmark_rounded,
    'detail.about_seasons': Icons.layers_rounded,
    'detail.about_rank': Icons.emoji_events_rounded,
    'detail.about_status': Icons.circle_rounded,
    'detail.about_format': Icons.live_tv_rounded,
    'detail.about_network': Icons.cell_tower_rounded,
    'detail.about_budget': Icons.payments_rounded,
    'detail.about_collection': Icons.folder_special_rounded,
  };

  /// Status is the one fact that is a STATE, so it is the one that earns a
  /// colour: still going, done, or stopped. Matched on the catalogue's own
  /// code, never on the translated word — an unrecognised status simply stays
  /// neutral.
  static Color? _statusColor(RecordFact fact) {
    final v = '${fact.raw ?? fact.value}'.toLowerCase().replaceAll('_', ' ');
    if (v.contains('releasing') ||
        v.contains('airing') ||
        v.contains('ongoing') ||
        v.contains('returning')) {
      return const Color(0xFF3FB950);
    }
    if (v.contains('finished') ||
        v.contains('ended') ||
        v.contains('complete')) {
      return const Color(0xFF8B949E);
    }
    if (v.contains('cancelled') ||
        v.contains('canceled') ||
        v.contains('hiatus')) {
      return const Color(0xFFE5484D);
    }
    if (v.contains('not yet') ||
        v.contains('upcoming') ||
        v.contains('planned')) {
      return const Color(0xFFD29922);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final airing = _NextEpisode.shows(record);
    if (record.facts.isEmpty && record.tags.isEmpty && !airing) {
      // A bare SizedBox here left the tab a viewport-tall void with a strip
      // over it, which reads as a page that failed to draw rather than a
      // record with nothing in it. The detail page no longer offers the tab
      // for such a record at all; this stands for the thin ones it cannot
      // judge, and for a record whose facts arrive later.
      return DetailEmptyState(
        icon: Icons.info_outline_rounded,
        message: 'detail.no_about'.tr(),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // First, because it is the only fact here that changes while it is
          // being looked at. Everything below it was true last year and will be
          // true next year.
          if (airing) ...[
            _NextEpisode(record: record),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (context, c) {
              final columns = c.maxWidth >= 520 ? 3 : 2;
              final width = (c.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final fact in record.facts)
                    SizedBox(
                      width: width,
                      child: _FactCell(
                        icon: _icons[fact.labelKey] ?? Icons.info_rounded,
                        label: fact.labelKey.tr(),
                        value: factText(context, fact),
                        // Only the status cell is coloured; everywhere else a
                        // colour would be decoration pretending to be meaning.
                        accent: fact.labelKey == 'detail.about_status'
                            ? _statusColor(fact)
                            : null,
                      ),
                    ),
                ],
              );
            },
          ),
          if (record.tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in record.tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      t,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// When the next episode lands, as a clock that is actually running.
///
/// It began as one line of text — "next episode in 3d 4h" — computed once when
/// the page was built and never again. It looked the same whether it had been
/// worked out a second ago or an hour ago, which for the one number on the page
/// whose whole value is that it is counting down is the wrong shape entirely.
///
/// It lives here rather than in the header because of what it is: a fact about
/// the title, from the catalogue, exactly like the studio and the rank beneath
/// it — and unlike Play, Download and Continue, which are things to do. In the
/// header it sat between the source row and the play button and pushed both
/// down the screen on every airing series, to say something nobody had opened
/// the page to be told first.
class _NextEpisode extends StatefulWidget {
  const _NextEpisode({required this.record});

  final RecordInfo record;

  /// Not once the date is more than a day behind: the record is old then.
  static bool shows(RecordInfo record) {
    final at = record.nextAiringAt;
    if (at == null) return false;
    final now = DateTime.now();
    return record.nextAiringIsDateOnly
        ? _daysUntil(at, now) >= -1
        : at.isAfter(now.subtract(const Duration(days: 1)));
  }

  /// By the calendar, so a day the clocks change still counts as one.
  static int _daysUntil(DateTime day, DateTime now) => DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

  @override
  State<_NextEpisode> createState() => _NextEpisodeState();
}

class _NextEpisodeState extends State<_NextEpisode> {
  /// Set when the clock reaches zero.
  ///
  /// The page does not reload itself: the record came from AniList and the
  /// episode number will not change the instant it airs, so refetching would
  /// spend a request to redraw the same thing. Saying it is airing is both
  /// true and the whole of what a viewer wants at that moment.
  late bool _aired = _isPast;

  bool get _isPast => !widget.record.nextAiringAt!.isAfter(DateTime.now());

  @override
  void didUpdateWidget(_NextEpisode old) {
    super.didUpdateWidget(old);
    if (old.record.nextAiringAt != widget.record.nextAiringAt) _aired = _isPast;
  }

  /// The day as this viewer writes dates, with its name.
  String _day(DateTime at) {
    final locale = Localizations.localeOf(context).toString();
    final pattern = AppDates.pattern;
    final day = pattern.isEmpty
        ? DateFormat.MMMMEEEEd(locale).format(at)
        : '${DateFormat.EEEE(locale).format(at)}, '
              '${AppDates.format(at, locale: locale, pattern: pattern)}';
    return toBeginningOfSentenceCase(day, locale);
  }

  String _dayAndTime(DateTime at) => 'detail.airs_at'.tr(
    args: [
      _day(at),
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(at),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      ),
    ],
  );

  /// TMDB gives a day and no hour, so there is nothing to count down to.
  Widget _dateOnly(DateTime at, int? episode) {
    final days = _NextEpisode._daysUntil(at, DateTime.now());
    final season = widget.record.nextSeason;
    final place = [
      if (season != null && season > 0)
        'episodes.season_n'.tr(args: ['$season']),
      if (episode != null) 'detail.episode_n'.tr(args: ['$episode']),
    ].join(' · ');
    final when = switch (days) {
      < 0 => 'detail.airing_now'.tr(),
      0 => 'trakt.today'.tr(),
      1 => 'trakt.tomorrow'.tr(),
      _ => 'release_notify.in_days'.tr(args: ['$days']),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 6),
        Text(
          toBeginningOfSentenceCase(when),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            height: 1.25,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          [if (place.isNotEmpty) place, _day(at)].join('\n'),
          style: _detailStyle,
        ),
      ],
    );
  }

  static const TextStyle _detailStyle = TextStyle(
    color: AppColors.textSecondary,
    fontSize: 13,
    height: 1.4,
  );

  @override
  Widget build(BuildContext context) {
    final at = widget.record.nextAiringAt!;
    final number = widget.record.nextEpisode;
    final episode = number != null && number > 0 ? number : null;
    final dateOnly = widget.record.nextAiringIsDateOnly;
    final width = MediaQuery.sizeOf(context).width;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.schedule_rounded,
                      size: 14,
                      color: AppColors.textHint,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        dateOnly || (episode == null && !_aired)
                            ? 'home.next_episode'.tr()
                            : _aired
                            ? 'detail.airing_now'.tr()
                            : 'detail.next_episode_label'.tr(
                                args: ['$episode'],
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ),
                  ],
                ),
                if (dateOnly) _dateOnly(at, episode),
                if (!dateOnly && !_aired) ...[
                  const SizedBox(height: 10),
                  // Scaled down rather than overflowed, whatever is left.
                  //
                  // Four groups of two cards is the widest this gets, and the
                  // width it needs is not something the card can know: the
                  // labels under the digits are translated, a hundred-day wait
                  // adds a third digit, and the whole row grows with the
                  // system text size. [FittedBox] makes the answer arithmetic
                  // instead of a threshold that is right on the phones it was
                  // measured on.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: FlipClock(
                      target: at,
                      // Narrow phones in the wild are 320pt, and the full-size
                      // cards do not fit there. The compact set does, and
                      // starting compact beats being scaled down to it.
                      compact: width < 420,
                      onFinished: () {
                        if (mounted) setState(() => _aired = true);
                      },
                    ),
                  ),
                ],
                if (!dateOnly) ...[
                  const SizedBox(height: 8),
                  Text(_dayAndTime(at), style: _detailStyle),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One fact: what kind of thing it is, what it is called, and what it says.
class _FactCell extends StatelessWidget {
  const _FactCell({
    required this.icon,
    required this.label,
    required this.value,
    this.accent,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Set only for a fact whose value is a state — see [DetailAboutTab].
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(10, 9, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 1, end: 9),
            child: Icon(
              icon,
              // The status dot is small because it IS a dot; every other glyph
              // is a label for its row.
              size: accent != null ? 10 : 16,
              color: accent ?? AppColors.textHint,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textHint,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accent ?? AppColors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
