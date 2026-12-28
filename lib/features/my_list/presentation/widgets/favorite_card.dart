import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/content/catalogue.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/presentation/widgets/home_shared_widgets.dart';
import 'package:soplay/features/my_list/domain/entities/favorite_entity.dart';
import 'package:soplay/features/tracker/domain/release_entry.dart';

class FavoriteCard extends StatelessWidget {
  const FavoriteCard({
    super.key,
    required this.item,
    required this.onTap,
    this.onLongPress,
    this.synced = false,
    this.release,
  });

  final FavoriteEntity item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  final bool synced;

  /// What is new and unseen, for a followed title.
  final ReleaseEntry? release;

  static String _newLabel(ReleaseEntry release) {
    final what = release.isReading ? 'chapter' : 'episode';
    return release.newCount == 1
        ? 'release_notify.callout_new_$what'.tr()
        : 'release_notify.callout_new_${what}s'.tr(
            args: ['${release.newCount}'],
          );
  }

  static const double titleFontSize = 12;
  static const double titleLineHeight = 1.18;
  static const double metaFontSize = 10.5;
  static const double metaLineHeight = 1.2;
  static const double metaGap = 3;

  @override
  Widget build(BuildContext context) {
    final release = this.release;
    final title = item.title.trim().isEmpty
        ? 'my_list.untitled'.tr()
        : item.title.trim();
    final description = item.description.trim();
    final meta = description.isNotEmpty
        ? description
        : Catalogue.displayName(item.provider.trim());

    return HoverTap(
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  HomeNetworkImage(
                    url: item.thumbnail,
                    borderRadius: BorderRadius.zero,
                    placeholderIcon: Icons.movie_outlined,
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SizedBox(
                      height: 44,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [Color(0xB0000000), Color(0x00000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.52),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.bookmark_rounded,
                        color: Colors.white,
                        size: 16,
                      ),
                    ),
                  ),
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Tooltip(
                      message:
                          (synced
                                  ? 'my_list.saved_account'
                                  : 'my_list.saved_local')
                              .tr(),
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.52),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Icon(
                          synced
                              ? Icons.cloud_done_rounded
                              : Icons.cloud_off_rounded,
                          color: synced
                              ? AppColors.primary
                              : Colors.white.withValues(alpha: 0.8),
                          size: 13,
                        ),
                      ),
                    ),
                  ),
                  if (release != null)
                    PositionedDirectional(
                      start: 6,
                      end: 6,
                      bottom: 6,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primary,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _newLabel(release),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 7),
          FixedTextLines(
            fontSize: titleFontSize,
            lineHeight: titleLineHeight,
            lines: 2,
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: titleFontSize,
                fontWeight: FontWeight.w700,
                height: titleLineHeight,
              ),
            ),
          ),
          const SizedBox(height: metaGap),
          FixedTextLines(
            fontSize: metaFontSize,
            lineHeight: metaLineHeight,
            child: meta.isEmpty
                ? null
                : Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: metaFontSize,
                      fontWeight: FontWeight.w500,
                      height: metaLineHeight,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
