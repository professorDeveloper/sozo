import 'package:cached_network_image/cached_network_image.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_defaults.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';

class StremioLogo extends StatelessWidget {
  const StremioLogo({super.key, this.url, this.size = 36});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cache = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.28),
      child: ColoredBox(
        color: AppColors.surfaceVariant,
        child: CachedNetworkImage(
          imageUrl: url ?? StremioDefaults.icon,
          width: size,
          height: size,
          memCacheWidth: cache,
          fit: BoxFit.contain,
          placeholder: (_, _) => _fallback(),
          errorWidget: (_, _, _) => _fallback(),
        ),
      ),
    );
  }

  Widget _fallback() => SizedBox(
    width: size,
    height: size,
    child: Icon(
      Icons.extension_rounded,
      size: size * 0.55,
      color: AppColors.primary,
    ),
  );
}

class StremioBadge extends StatelessWidget {
  const StremioBadge(this.text, {super.key, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// What an addon brings, in a few words each.
List<String> stremioOffers(StremioManifest m) => [
  if (m.catalogs.any((c) => c.browsable || c.searchable))
    'stremio.offers_catalogues'.tr(),
  if (m.offers('meta')) 'stremio.offers_pages'.tr(),
  if (m.offers('stream')) 'stremio.offers_streams'.tr(),
  if (m.offers('subtitles')) 'stremio.offers_subtitles'.tr(),
];

class StremioAddonRow extends StatelessWidget {
  const StremioAddonRow({
    super.key,
    required this.addon,
    required this.busy,
    required this.onToggle,
    required this.onReload,
    required this.onRemove,
    this.onConfigure,
    this.onMoveUp,
    this.onMoveDown,
  });

  final StremioAddon addon;
  final bool busy;
  final ValueChanged<bool> onToggle;
  final VoidCallback onReload;
  final VoidCallback onRemove;
  final VoidCallback? onConfigure;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final offers = stremioOffers(addon.manifest).join(' · ');
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: () => onToggle(!addon.enabled),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 2, 10),
          child: Row(
            children: [
              Opacity(
                opacity: addon.enabled ? 1 : 0.45,
                child: StremioLogo(url: addon.manifest.logo),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      addon.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: addon.enabled
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      offers.isEmpty ? addon.host : offers,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textHint,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              if (busy)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else ...[
                Switch.adaptive(
                  value: addon.enabled,
                  onChanged: onToggle,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.primary,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                PopupMenuButton<VoidCallback>(
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: AppColors.textSecondary,
                  ),
                  color: AppColors.surface,
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    if (onMoveUp != null)
                      _item(
                        onMoveUp!,
                        Icons.arrow_upward_rounded,
                        'stremio.move_up',
                      ),
                    if (onMoveDown != null)
                      _item(
                        onMoveDown!,
                        Icons.arrow_downward_rounded,
                        'stremio.move_down',
                      ),
                    _item(onReload, Icons.refresh_rounded, 'stremio.reload'),
                    if (onConfigure != null)
                      _item(
                        onConfigure!,
                        Icons.tune_rounded,
                        'stremio.open_settings',
                      ),
                    _item(
                      onRemove,
                      Icons.delete_outline_rounded,
                      'stremio.remove',
                      destructive: true,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<VoidCallback> _item(
    VoidCallback action,
    IconData icon,
    String key, {
    bool destructive = false,
  }) {
    final color = destructive ? AppColors.error : AppColors.textPrimary;
    return PopupMenuItem(
      value: action,
      child: Row(
        children: [
          Icon(icon, size: 19, color: color),
          const SizedBox(width: 12),
          Flexible(
            child: Text(key.tr(), style: TextStyle(color: color)),
          ),
        ],
      ),
    );
  }
}

class StremioRecommendedRow extends StatelessWidget {
  const StremioRecommendedRow({
    super.key,
    required this.addon,
    required this.busy,
    required this.onTap,
  });

  final RecommendedStremioAddon addon;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        mouseCursor: clickCursor,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
          child: Row(
            children: [
              StremioLogo(url: addon.logo),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      addon.name,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      addon.aboutKey.tr(),
                      style: const TextStyle(
                        color: AppColors.textHint,
                        fontSize: 12.5,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Icon(
                  Icons.add_circle_outline_rounded,
                  size: 22,
                  color: onTap == null ? AppColors.textHint : AppColors.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
