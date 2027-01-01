import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/moments/domain/moment.dart';

/// Room under the picture for [MomentCard]'s two lines.
double momentCaptionHeight(BuildContext context, {bool withTitle = true}) =>
    10 + MediaQuery.textScalerOf(context).scale(withTitle ? 36 : 18);

/// The frame of the scene, and where in the title it is.
class MomentCard extends StatelessWidget {
  const MomentCard({
    super.key,
    required this.moment,
    required this.onTap,
    required this.onLongPress,
    this.withTitle = true,
  });

  final Moment moment;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// Off on the title's own page.
  final bool withTitle;

  @override
  Widget build(BuildContext context) {
    final picture = getIt<MomentsService>().pictureOf(moment.id);
    final episode =
        moment.place ??
        (moment.episode == null
            ? null
            : 'home.ep_number'.tr(args: ['${moment.episode}']));
    final time = momentTime(moment.at);
    return Semantics(
      button: true,
      label: [if (withTitle) moment.title, ?episode, time].join(', '),
      excludeSemantics: true,
      child: HoverTap(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: AppColors.surfaceVariant),
                    if (picture != null)
                      Image.file(
                        picture,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      )
                    else
                      HomeNetworkImage(
                        url: moment.thumbnail,
                        borderRadius: BorderRadius.zero,
                        placeholderIcon: Icons.movie_outlined,
                      ),
                    PositionedDirectional(
                      end: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          child: Text(
                            time,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (moment.progress > 0)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: LinearProgressIndicator(
                          value: moment.progress,
                          minHeight: 3,
                          backgroundColor: Colors.white.withValues(alpha: 0.3),
                          valueColor: AlwaysStoppedAnimation(AppColors.primary),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (withTitle || episode != null) const SizedBox(height: 6),
            if (withTitle)
              Text(
                moment.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            if (episode != null)
              Text(
                episode,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
