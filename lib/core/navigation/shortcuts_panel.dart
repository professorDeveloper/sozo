import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/navigation/nav_controller.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// Every key of the computer app on one page: the app's, then the player's.
Future<void> showShortcutsPanel(BuildContext context) =>
    showAdaptiveModal<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      desktopMaxWidth: 760,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => const ShortcutsPanel(),
    );

class ShortcutsPanel extends StatelessWidget {
  const ShortcutsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final mac = defaultTargetPlatform == TargetPlatform.macOS;
    String mod(String key) => mac ? '⌘ $key' : 'Ctrl $key';
    final tabs = getIt<NavController>().tabCount.clamp(1, 9);
    final seek = getIt<HiveService>().getDoubleTapSeekSeconds();
    final app = [
      ('${mod('K')}  ·  /', 'navigation.search'.tr()),
      ('${mod('1')} – $tabs', 'desktop.key_tabs'.tr()),
      (mac ? '⌘ [' : 'Alt ←', 'general.back'.tr()),
      ('Esc', 'desktop.key_close'.tr()),
      ('F5  ·  ${mod('R')}', 'desktop.refresh'.tr()),
      (mac ? '⌃ ⌘ F' : 'F11', 'player.fullscreen'.tr()),
      (mod(','), 'general.settings'.tr()),
      ('PgUp / PgDn  ·  Home / End', 'desktop.key_page'.tr()),
      ('⇧ ${'desktop.key_wheel'.tr()}', 'desktop.key_row'.tr()),
      ('?', 'player.shortcut_help'.tr()),
    ];
    final player = [
      ('${'player.key_space'.tr()}  ·  K', 'player.shortcut_play_pause'.tr()),
      ('← / →', 'player.shortcut_seek'.tr(args: ['$seek'])),
      ('J / L', 'player.shortcut_seek_long'.tr(args: ['${seek * 3}'])),
      (', / .', 'player.shortcut_frame'.tr()),
      ('0 – 9', 'player.shortcut_decile'.tr()),
      ('↑ / ↓', 'player.shortcut_volume'.tr()),
      ('M', 'player.shortcut_mute'.tr()),
      ('< / >  ·  [ / ]', 'player.shortcut_speed'.tr()),
      ('P / N', 'player.shortcut_episode'.tr()),
      ('S', 'player.subtitles'.tr()),
      ('C', 'player.shortcut_subtitles_toggle'.tr()),
      ('A', 'player.audio_track'.tr()),
      ('F  ·  F11', 'player.fullscreen'.tr()),
      ('I  ·  ⇧ I', 'player.shortcut_pip'.tr()),
      ('Home / End', 'player.shortcut_start_end'.tr()),
      ('Esc', 'player.shortcut_escape'.tr()),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 12, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'player.shortcuts_title'.tr(),
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final groups = [
                  _Group(title: 'desktop.keys_everywhere'.tr(), keys: app),
                  _Group(title: 'profile.section_player'.tr(), keys: player),
                ];
                return Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: box.maxWidth < 600
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 20,
                          children: groups,
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 28,
                          children: [
                            for (final group in groups) Expanded(child: group),
                          ],
                        ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.keys});

  final String title;
  final List<(String, String)> keys;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          title,
          style: const TextStyle(
            color: AppColors.textHint,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      for (final (legend, what) in keys)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 5,
                child: Text(
                  what,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13.5,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 4,
                child: Text(
                  legend,
                  // Key names read the same way in every language.
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 13,
                    height: 1.35,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
