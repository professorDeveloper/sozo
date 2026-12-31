import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/localization/app_language.dart';
import 'package:soplay/core/localization/language_picker.dart';
import 'package:soplay/core/navigation/shortcuts_panel.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/core/widgets/inline_search_field.dart';
import 'package:soplay/features/app_lock/domain/repositories/app_lock_repository.dart';
import 'package:soplay/features/profile/presentation/settings_index.dart';
import 'package:soplay/features/profile/presentation/widgets/adult_opt_in.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_reveal.dart';
import 'package:soplay/features/profile/presentation/widgets/settings_tiles.dart';
import 'package:soplay/features/onboarding/presentation/onboarding_navigation.dart';

/// Everything the user can configure about the app itself.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, this.embedded = false});

  /// Shown as a panel inside the desktop Profile shell rather than pushed as
  /// its own route. See [SettingsPageScaffold.embedded].
  final bool embedded;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final HiveService _hive = getIt<HiveService>();
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _search.addListener(() {
      final query = _search.text.trim();
      if (query != _query) setState(() => _query = query);
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Opens the page a result is on, at the row it names.
  void _openHit(SettingsHit hit) {
    final entry = hit.entry;
    FocusManager.instance.primaryFocus?.unfocus();
    if (entry != null) SettingsReveal.arm(entry.title.tr());
    if (hit.place == settingsHome) {
      _search.clear();
    } else {
      hit.place.open(context);
    }
  }

  List<Widget> _results() {
    final hits = searchSettings(_query, SettingsScope.current());
    if (hits.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 12),
          child: Text(
            'settings_search.none'.tr(args: [_query]),
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      ];
    }
    return [
      SettingsCard(
        children: [
          for (final (i, hit) in hits.indexed) ...[
            if (i > 0) const SettingsDivider(),
            SettingsNavTile(
              icon: hit.place.icon,
              title: hit.title,
              subtitle: hit.path,
              onTap: () => _openHit(hit),
            ),
          ],
        ],
      ),
    ];
  }

  /// The one 18+ switch. Turning it on asks once whether the viewer is an
  /// adult; turning it off never asks. Either way every list built from it is
  /// rebuilt at once — the sources the picker offers, and Home, whose
  /// catalogue the backend now answers differently.
  Future<void> _setAdult(bool value) async {
    if (!await applyAdultOptIn(context, value)) return;
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final lockOn = getIt<AppLockRepository>().isEnabled;
    return SettingsPageScaffold(
      embedded: widget.embedded,
      title: 'profile.settings_title'.tr(),
      children: [
        InlineSearchField(
          hint: 'settings_search.hint'.tr(),
          controller: _search,
        ),
        const SizedBox(height: 18),
        if (_query.isNotEmpty)
          ..._results()
        else ...[
          SettingsLabel(
            'profile.section_general'.tr(),
            featureIds: const ['home_rails', 'change_source', 'winter_mode'],
          ),
          SettingsCard(
            children: [
              // The page, not a dropdown. Eleven languages in a menu that opens
              // over the row is a list nobody can read in their own script — and
              // the page that does it properly already existed for first run.
              SettingsNavTile(
                icon: Icons.translate_rounded,
                title: 'profile.language'.tr(),
                subtitle: 'profile.language_desc'.tr(),
                value: AppLanguage.labelOf(context.locale.languageCode),
                onTap: () => openLanguagePage(context),
              ),
              const SettingsDivider(),
              SettingsNavTile(
                icon: Icons.auto_awesome_rounded,
                title: 'onboarding.personalize_title'.tr(),
                subtitle: 'onboarding.personalize_subtitle'.tr(),
                onTap: () => startPersonalize(context),
              ),
              const SettingsDivider(),
              SettingsNavTile(
                icon: Icons.palette_outlined,
                title: 'appearance.title'.tr(),
                subtitle: 'appearance.entry_subtitle'.tr(),
                featureId: 'home_rails',
                leadsTo: const ['winter_mode'],
                trailing: const SettingsAccentChevron(),
                onTap: () => context.push('/appearance'),
              ),
              const SettingsDivider(),
              SettingsNavTile(
                icon: Icons.view_week_rounded,
                title: 'profile.nav_style'.tr(),
                onTap: () => context.push('/navbar'),
              ),
              const SettingsDivider(),
              SettingsNavTile(
                icon: Icons.play_circle_outline_rounded,
                title: 'profile.section_player'.tr(),
                featureId: 'change_source',
                onTap: () => context.push('/player-settings'),
              ),
              if (isDesktopPlatform) ...[
                const SettingsDivider(),
                SettingsNavTile(
                  icon: Icons.keyboard_outlined,
                  title: 'player.shortcuts_title'.tr(),
                  onTap: () => showShortcutsPanel(context),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          SettingsLabel('profile.section_content'.tr()),
          SettingsCard(
            children: [
              if (!kStoreEdition) ...[
                SettingsSwitchTile(
                  icon: Icons.eighteen_up_rating_outlined,
                  title: 'profile.adult_content'.tr(),
                  subtitle: ProfileScope.isKids
                      ? 'profiles.adult_kids_off'.tr()
                      : 'profile.adult_content_desc'.tr(),
                  value: _hive.showAdultContent,
                  enabled: !ProfileScope.isKids,
                  onChanged: _setAdult,
                ),
                const SettingsDivider(),
              ],
              // How often follows are checked lives with the rest of what
              // decides when Sozo speaks up.
              SettingsNavTile(
                icon: Icons.notifications_rounded,
                title: 'release_notify.settings_title'.tr(),
                subtitle: 'release_notify.settings_entry_subtitle'.tr(),
                onTap: () => context.push('/notification-settings'),
              ),
              const SettingsDivider(),
              SettingsNavTile(
                icon: Icons.auto_mode_rounded,
                title: 'automation.title'.tr(),
                subtitle: 'automation.entry_subtitle'.tr(),
                onTap: () async {
                  await context.push('/automation');
                  if (mounted) setState(() {});
                },
              ),
            ],
          ),
          const SizedBox(height: 20),
          SettingsLabel('app_lock.section_label'.tr()),
          SettingsCard(
            children: [
              SettingsNavTile(
                icon: Icons.lock_rounded,
                title: 'app_lock.app_lock'.tr(),
                value: lockOn
                    ? 'app_lock.state_on'.tr()
                    : 'app_lock.state_off'.tr(),
                valueColor: lockOn ? AppColors.primary : null,
                onTap: () async {
                  await context.push('/app-lock-settings');
                  if (mounted) setState(() {});
                },
              ),
              if (_hive.isLoggedIn && !ProfileScope.isKids) ...[
                const SettingsDivider(),
                SettingsNavTile(
                  icon: Icons.shield_outlined,
                  title: 'social.privacy_title'.tr(),
                  subtitle: 'social.privacy_entry_subtitle'.tr(),
                  onTap: () => context.push('/friends/privacy'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 20),
          SettingsLabel(
            'profile.section_data'.tr(),
            featureIds: const ['backup'],
          ),
          SettingsCard(
            children: [
              SettingsNavTile(
                icon: Icons.backup_outlined,
                title: 'backup.title'.tr(),
                featureId: 'backup',
                onTap: () => context.push('/backup'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
