import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/glass/glass_surface.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';

/// Where everything in the search header stands, open and folded.
///
/// The page leaves [expanded] free at its top and folds the header over the
/// first [range] points of its scroll, so the header's foot and the page move
/// as one.
@immutable
class SearchHeaderMetrics {
  const SearchHeaderMetrics._({
    required this.topPad,
    required this.title,
    required this.field,
  });

  factory SearchHeaderMetrics.of(
    BuildContext context, {
    required double topPad,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    return SearchHeaderMetrics._(
      topPad: topPad,
      title: math.max(
        SearchRoundAction.size,
        scaler.scale(titleSize) * lineHeightFor(context, 1.2),
      ),
      field: 48 + (scaler.scale(fieldSize) - fieldSize),
    );
  }

  static const double titleSize = 30;
  static const double fieldSize = 16;

  final double topPad;
  final double title;
  final double field;

  double get rowTop => topPad + 6;

  double get expanded => rowTop + title + 12 + field + 12;
  double get collapsed => rowTop + field + 8;
  double get range => expanded - collapsed;

  /// The bar of a computer, which does not fold.
  double get computer => topPad + 12 + field + 12;

  double fieldTop(double t) => lerpDouble(rowTop + title + 12, rowTop, t)!;
  double height(double t) => lerpDouble(expanded, collapsed, t)!;
}

/// The search tab's header: a large title with its actions, and the field
/// under it. As the page scrolls the title leaves and the field rises into its
/// place, narrowing to stand beside the actions, which never move.
class SearchStickyHeader extends StatelessWidget {
  const SearchStickyHeader({
    super.key,
    required this.progress,
    required this.topPad,
    required this.controller,
    required this.focus,
    required this.hasActiveFilter,
    required this.showFilter,
    required this.onFilterTap,
    this.onMultiSearchTap,
    this.onTorrentTap,
    required this.onQueryChanged,
    required this.onSubmitted,
    required this.onClear,
    this.voiceButton,
    this.stretch = 0,
  });

  /// How far the page is pulled down past its top, in points.
  final double stretch;

  /// Shown inside the field while it is empty, where the clear button sits once
  /// there is something to clear. Null on the platforms with no recogniser.
  final Widget? voiceButton;

  /// How far the header is folded, 0 to 1.
  final double progress;
  final double topPad;
  final TextEditingController controller;
  final FocusNode focus;
  final bool hasActiveFilter;

  /// Hidden when the current provider exposes no genres — an empty filter
  /// sheet is worse than no button.
  final bool showFilter;
  final VoidCallback onFilterTap;
  final VoidCallback? onMultiSearchTap;

  /// Jumps to the torrent search with whatever is typed. Null where torrents
  /// are unavailable (iOS, desktop), so the action is absent rather than
  /// present and failing.
  final VoidCallback? onTorrentTap;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final metrics = SearchHeaderMetrics.of(context, topPad: topPad);
    final t = progress.clamp(0.0, 1.0);
    final titleShown = 1 - (t / 0.6).clamp(0.0, 1.0);
    // The two that matter over a list of results stay; the field takes the
    // third one's room.
    final kept = [
      if (onMultiSearchTap != null)
        SearchRoundAction(
          icon: Icons.travel_explore_rounded,
          label: 'search.all_source_search'.tr(),
          onTap: onMultiSearchTap!,
        ),
      if (showFilter)
        SearchRoundAction(
          icon: Icons.tune_rounded,
          label: 'ux.filters'.tr(),
          onTap: onFilterTap,
          selected: hasActiveFilter,
        ),
    ];
    if (isDesktopPlatform) return _computerBar(metrics, kept);
    final keptWidth = kept.length * (SearchRoundAction.size + _gap);
    // Straight up while the title is there, then in beside the actions: never
    // over them.
    final beside = Curves.easeOutCubic.transform(t);

    return SizedBox(
      height: metrics.height(t),
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          // Nothing passes under the header until it is folded.
          Positioned.fill(
            child: GlassEdge.frosted(
              visibility: ((t - 0.7) / 0.3).clamp(0.0, 1.0),
            ),
          ),
          if (titleShown > 0)
            PositionedDirectional(
              top: metrics.rowTop - 14 * t,
              start: 16,
              end: 16,
              height: metrics.title,
              child: Row(
                children: [
                  Expanded(child: _title(context, titleShown)),
                  if (onTorrentTap != null)
                    Opacity(
                      opacity: titleShown,
                      child: SearchRoundAction(
                        icon: Icons.hub_rounded,
                        label: 'ux.torrents'.tr(),
                        onTap: onTorrentTap!,
                      ),
                    ),
                  SizedBox(width: keptWidth),
                ],
              ),
            ),
          PositionedDirectional(
            top: metrics.fieldTop(t),
            start: 16,
            end: 16 + keptWidth * beside,
            height: metrics.field,
            child: _SearchField(
              controller: controller,
              focus: focus,
              onChanged: onQueryChanged,
              onSubmitted: onSubmitted,
              onClear: onClear,
              voiceButton: voiceButton,
            ),
          ),
          PositionedDirectional(
            top: metrics.rowTop,
            end: 16,
            height: lerpDouble(metrics.title, metrics.field, t),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, action) in kept.indexed) ...[
                  if (i > 0) const SizedBox(width: _gap),
                  action,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// One line that stays: the field, no longer than a line is read, and the
  /// actions right after it.
  Widget _computerBar(SearchHeaderMetrics metrics, List<Widget> actions) =>
      SizedBox(
        height: metrics.computer,
        child: ColoredBox(
          color: AppColors.background,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 12),
            child: Row(
              spacing: _gap,
              children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SizedBox(
                      height: metrics.field,
                      child: _SearchField(
                        controller: controller,
                        focus: focus,
                        onChanged: onQueryChanged,
                        onSubmitted: onSubmitted,
                        onClear: onClear,
                        voiceButton: voiceButton,
                      ),
                    ),
                  ),
                ),
                ...actions,
              ],
            ),
          ),
        ),
      );

  Widget _title(BuildContext context, double shown) => Transform.scale(
    // Grows with the pull, as the system's large titles do.
    scale: 1 + (stretch / 900).clamp(0.0, 0.12),
    alignment: AlignmentDirectional.centerStart.resolve(
      Directionality.of(context),
    ),
    child: Text(
      'search.title'.tr(),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: AppColors.textPrimary.withValues(alpha: shown),
        fontSize: SearchHeaderMetrics.titleSize,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        height: lineHeightFor(context, 1.2),
      ),
    ),
  );
}

/// A round action of the header: a light disc, over the page and over the
/// bar's glass alike.
class SearchRoundAction extends StatelessWidget {
  const SearchRoundAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  static const double size = 44;

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: IconButton(
      onPressed: onTap,
      tooltip: label,
      constraints: const BoxConstraints.tightFor(width: size, height: size),
      padding: EdgeInsets.zero,
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? Colors.white
            : Colors.white.withValues(alpha: 0.09),
        shape: const CircleBorder(),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(
        icon,
        size: 21,
        color: selected ? Colors.black : AppColors.textPrimary,
      ),
    ),
  );
}

/// Only the pieces that actually change rebuild on a keystroke: the clear icon
/// listens to the controller, the border listens to the focus node, and the
/// [TextField] itself is passed through untouched.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    this.voiceButton,
  });

  final Widget? voiceButton;

  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: controller,
      focusNode: focus,
      cursorColor: AppColors.primary,
      textInputAction: TextInputAction.search,
      textAlignVertical: TextAlignVertical.center,
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontSize: SearchHeaderMetrics.fieldSize,
      ),
      decoration: InputDecoration(
        filled: false,
        hintText: 'search.hint'.tr(),
        hintMaxLines: 1,
        hintStyle: const TextStyle(
          color: AppColors.textHint,
          fontSize: SearchHeaderMetrics.fieldSize,
        ),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.textHint,
          size: 20,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            // Microphone while there is nothing to clear, clear button once
            // there is. They never both apply, so the two share one slot rather
            // than crowding the field with a second icon.
            if (value.text.isEmpty) {
              return voiceButton ?? const SizedBox.shrink();
            }
            const icon = Icon(
              Icons.close_rounded,
              color: AppColors.textHint,
              size: 18,
            );
            // Android TV: the clear (X) is the only way to drop a query
            // without a hardware keyboard, so it needs to be a focus stop.
            if (isTvPlatform) {
              return TvFocusable(
                onPressed: onClear,
                borderRadius: 9,
                child: icon,
              );
            }
            return IconButton(
              tooltip: 'general.clear'.tr(),
              onPressed: onClear,
              icon: icon,
            );
          },
        ),
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        isDense: true,
      ),
      onChanged: onChanged,
      // The keyboard on a table hides nothing, so the caret stays.
      onEditingComplete: isDesktopPlatform ? controller.clearComposing : null,
      onSubmitted: (value) {
        if (!isDesktopPlatform) focus.unfocus();
        onSubmitted(value);
      },
      onTapOutside: (_) => focus.unfocus(),
    );

    return ListenableBuilder(
      listenable: focus,
      child: field,
      builder: (context, child) {
        final focused = focus.hasFocus;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          alignment: Alignment.center,
          // Focus reads as lit, not as outlined.
          decoration: ShapeDecoration(
            color: Colors.white.withValues(alpha: focused ? 0.15 : 0.09),
            shape: StadiumBorder(
              side: BorderSide(
                color: Colors.white.withValues(alpha: focused ? 0.28 : 0),
              ),
            ),
          ),
          child: child,
        );
      },
    );
  }
}
