import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/localization/line_height.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';

/// The heading over every rail on Home: the name, and a chevron beside it when
/// there is a page behind the rail. The whole strip opens that page.
class HomeSectionHeader extends StatelessWidget {
  const HomeSectionHeader({
    super.key,
    required this.title,
    this.onTap,
    this.badge,
  });

  final String title;
  final VoidCallback? onTap;
  final Widget? badge;

  static const double _fontSize = 19;
  static const EdgeInsetsGeometry _padding = EdgeInsetsDirectional.fromSTEB(
    16,
    20,
    16,
    12,
  );

  /// What stands in for the heading while its rail loads, at the same height.
  static Widget skeleton(BuildContext context, {required double width}) =>
      Padding(
        padding: _padding,
        child: FixedTextLines(
          fontSize: _fontSize,
          lineHeight: lineHeightFor(context, 1.2),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: HomeSkeletonBox(width: width, height: 15, radius: 4),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final strip = Padding(
      padding: _padding,
      child: Row(
        children: [
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: _fontSize,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                height: lineHeightFor(context, 1.2),
              ),
            ),
          ),
          if (tap != null) ...[
            const SizedBox(width: 2),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textHint,
              size: 22,
            ),
          ],
          if (badge case final badge?) ...[const SizedBox(width: 8), badge],
        ],
      ),
    );
    if (tap == null) return Semantics(header: true, child: strip);
    return HomeSectionTapTarget(
      onTap: () {
        HapticFeedback.selectionClick();
        tap();
      },
      child: strip,
    );
  }
}
