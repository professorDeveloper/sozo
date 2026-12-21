import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/torrent/torrent_engine.dart';
import 'package:soplay/core/widgets/app_buttons.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';
import 'package:soplay/features/stremio/domain/stremio_manifest.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';
import 'package:soplay/features/stremio/presentation/widgets/stremio_widgets.dart';

enum StremioSheetChoice { add, configure }

/// What an addon is and what it brings, before it is added.
class StremioAddonSheet extends StatelessWidget {
  const StremioAddonSheet({
    super.key,
    required this.manifest,
    required this.manifestUrl,
    required this.installed,
    required this.adultAllowed,
    required this.torrentsPlay,
  });

  final StremioManifest manifest;
  final String manifestUrl;
  final bool installed;
  final bool adultAllowed;
  final bool torrentsPlay;

  static Future<StremioSheetChoice?> show(
    BuildContext context, {
    required StremioManifest manifest,
    required String manifestUrl,
    required bool installed,
  }) => showAdaptiveModal<StremioSheetChoice>(
    context: context,
    backgroundColor: AppColors.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => StremioAddonSheet(
      manifest: manifest,
      manifestUrl: manifestUrl,
      installed: installed,
      adultAllowed:
          getIt.isRegistered<HiveService>() &&
          getIt<HiveService>().showAdultContent,
      torrentsPlay: TorrentEngine().isSupported,
    ),
  );

  static String _type(String type) => switch (type) {
    'movie' => 'search.movies'.tr(),
    'series' => 'search.series'.tr(),
    'channel' => 'live_tv.channels'.tr(),
    'tv' => 'TV',
    _ => type.isEmpty ? type : type[0].toUpperCase() + type.substring(1),
  };

  @override
  Widget build(BuildContext context) {
    final m = manifest;
    final offers = stremioOffers(m);
    final mustConfigure = m.configurationRequired;
    final blocked = m.adult && !adultAllowed;
    final usable = offers.isNotEmpty && !blocked && !mustConfigure;
    final notes = <(IconData, String)>[
      if (blocked)
        (
          Icons.block_rounded,
          'stremio.adult_off'.tr(
            namedArgs: {'setting': 'profile.adult_content'.tr()},
          ),
        ),
      if (mustConfigure)
        (Icons.tune_rounded, 'stremio.configure_required'.tr()),
      if (offers.isEmpty)
        (Icons.info_outline_rounded, 'stremio.offers_none'.tr()),
      if (usable &&
          StremioBridge.isSource(m) &&
          !m.offers('stream') &&
          _needsStreams(m))
        (Icons.info_outline_rounded, 'stremio.note_no_streams'.tr()),
      if (m.p2p && !torrentsPlay)
        (Icons.hub_outlined, 'stremio.note_torrents'.tr()),
      if (installed && usable)
        (Icons.swap_horiz_rounded, 'stremio.already'.tr()),
      if (StremioUrls.isPrivate(manifestUrl) && m.configurable)
        (Icons.lock_outline_rounded, 'stremio.note_private'.tr()),
    ];
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.paddingOf(context).bottom + 18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              StremioLogo(url: m.logo, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (m.version.isNotEmpty) 'v${m.version}',
                        Uri.tryParse(manifestUrl)?.host ?? '',
                      ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textHint,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (m.adult) const StremioBadge('18+', color: AppColors.error),
            ],
          ),
          if (m.description.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              m.description,
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13.5,
                height: 1.4,
              ),
            ),
          ],
          if (offers.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              'stremio.offers'.tr(),
              style: const TextStyle(
                color: AppColors.textHint,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final o in offers)
                  StremioBadge(o, color: AppColors.primary),
                for (final t in m.types.take(8)) StremioBadge(_type(t)),
              ],
            ),
          ],
          for (final (icon, text) in notes) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: AppColors.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          if (usable)
            AppPrimaryButton(
              label: (installed ? 'stremio.replace' : 'stremio.add').tr(),
              icon: installed ? Icons.swap_horiz_rounded : Icons.add_rounded,
              onPressed: () =>
                  Navigator.of(context).pop(StremioSheetChoice.add),
            ),
          if (mustConfigure)
            AppPrimaryButton(
              label: 'stremio.open_settings'.tr(),
              icon: Icons.open_in_new_rounded,
              onPressed: () =>
                  Navigator.of(context).pop(StremioSheetChoice.configure),
            )
          else if (m.configurable && !blocked) ...[
            const SizedBox(height: 10),
            AppSecondaryButton(
              label: 'stremio.open_settings'.tr(),
              icon: Icons.tune_rounded,
              onPressed: () =>
                  Navigator.of(context).pop(StremioSheetChoice.configure),
            ),
          ],
          if (!usable && !mustConfigure)
            AppSecondaryButton(
              label: 'general.close'.tr(),
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
    );
  }

  /// Titles under shared ids are played by other addons; ids of the addon's
  /// own usually bring their videos with the page.
  static bool _needsStreams(StremioManifest m) =>
      !m.offers('meta') || m.prefixesOf('meta').any((p) => p.startsWith('tt'));
}
