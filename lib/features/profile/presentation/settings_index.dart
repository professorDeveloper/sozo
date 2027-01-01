import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:soplay/core/bridge/bridge_control.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/core/localization/language_picker.dart';
import 'package:soplay/core/navigation/shortcuts_panel.dart';
import 'package:soplay/core/player/player_engine.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/storage/profile_scope.dart';
import 'package:soplay/core/system/extension_dns.dart';
import 'package:soplay/core/system/platform_utils.dart';
import 'package:soplay/core/text/search_fold.dart';
import 'package:soplay/core/theme/theme_controller.dart';
import 'package:soplay/features/app_lock/domain/repositories/app_lock_repository.dart';
import 'package:soplay/features/extensions/data/mangayomi_runtime.dart';
import 'package:soplay/features/jellyfin/presentation/pages/jellyfin_servers_page.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/onboarding/presentation/onboarding_navigation.dart';
import 'package:soplay/features/profile/presentation/pages/sources_page.dart';
import 'package:soplay/features/profile/presentation/widgets/player_controls_style_section.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';
import 'package:soplay/features/stremio/presentation/pages/stremio_addons_page.dart';

/// Everything the settings search can find.
///
/// `test/features/profile/settings_index_test.dart` reads the settings pages
/// and fails when one of their rows is missing here, so a new setting is added
/// in two places: its page, and the [SettingsPlace] of that page below.

/// What decides whether a setting exists on this device, for this viewer.
class SettingsScope {
  const SettingsScope({
    this.android = false,
    this.ios = false,
    this.tv = false,
    this.desktop = false,
    this.signedIn = false,
    this.kids = false,
    this.managesProfiles = false,
    this.engineChoice = false,
    this.controlsStyle = false,
    this.systemAccent = false,
    this.winter = false,
    this.lock = false,
    this.quietHours = false,
    bool hostsExtensions = false,
    bool mangayomi = false,
    bool jsSources = false,
    bool sourceDns = false,
    this.store = kStoreEdition,
  }) : hostsExtensions = hostsExtensions && !store,
       mangayomi = mangayomi && !store,
       jsSources = jsSources && !store,
       sourceDns = sourceDns && !store;

  factory SettingsScope.current() {
    final theme = getIt<ThemeController>();
    final signedIn = getIt<HiveService>().isLoggedIn;
    return SettingsScope(
      android: isAndroidPlatform,
      ios: isIosPlatform,
      tv: isTvPlatform,
      desktop: isDesktopPlatform,
      signedIn: signedIn,
      kids: ProfileScope.isKids,
      managesProfiles: signedIn && getIt<ProfileSession>().canManage,
      engineChoice: canChoosePlayerEngine,
      controlsStyle: PlayerControlsStyleSection.shown,
      systemAccent: theme.hasSystemAccent,
      winter: theme.isWinter,
      lock: getIt<AppLockRepository>().isEnabled,
      quietHours: getIt<NotificationService>().prefs.quiet.enabled,
      hostsExtensions: BridgeControl.canHost,
      mangayomi: MangayomiRuntime.isSupported,
      jsSources: JsRuntimeService.isSupported,
      sourceDns: ExtensionDns.isSupported,
    );
  }

  final bool android;
  final bool ios;
  final bool tv;
  final bool desktop;
  final bool signedIn;
  final bool kids;
  final bool managesProfiles;
  final bool engineChoice;
  final bool controlsStyle;
  final bool systemAccent;
  final bool winter;
  final bool lock;
  final bool quietHours;
  final bool hostsExtensions;
  final bool mangayomi;
  final bool jsSources;
  final bool sourceDns;
  final bool store;

  bool get phone => (android && !tv) || ios;
}

typedef SettingShown = bool Function(SettingsScope scope);

bool _always(SettingsScope _) => true;
bool _notInStore(SettingsScope s) => !s.store;

/// One row of a settings page.
class SettingsEntry {
  const SettingsEntry(
    this.title, {
    this.about,
    this.words = '',
    this.fullWords = '',
    this.topics = const [],
    this.shown = _always,
  });

  /// Translation keys: the row's own title, and the line under it.
  final String title;
  final String? about;

  /// What else people call it, in English, which is what the technical names
  /// are in every language.
  final String words;

  /// The same, for what only the full app has on that page.
  final String fullWords;

  /// The same in the viewer's language: `settings_search.words_<topic>`.
  final List<String> topics;

  final SettingShown shown;
}

/// A page settings live on. It is a result too, under its own title.
class SettingsPlace extends SettingsEntry {
  const SettingsPlace(
    super.title, {
    required this.icon,
    required this.open,
    this.file,
    this.under = 'profile.settings_title',
    this.listed = true,
    this.entries = const [],
    super.about,
    super.words,
    super.fullWords,
    super.topics,
    super.shown,
  });

  final IconData icon;
  final void Function(BuildContext context) open;

  /// The page the rows are drawn by, for the test that compares the two.
  final String? file;

  /// The title of the page this one is opened from.
  final String under;

  /// False when the page itself is no result, only its rows are.
  final bool listed;
  final List<SettingsEntry> entries;
}

const _pages = 'lib/features/profile/presentation/pages';

void Function(BuildContext) _route(String path) =>
    (context) => context.push(path);

/// The Settings page itself, for the rows that are set right on it.
final SettingsPlace settingsHome = SettingsPlace(
  'profile.settings_title',
  icon: Icons.eighteen_up_rating_outlined,
  open: _route('/settings'),
  file: '$_pages/settings_page.dart',
  listed: false,
  entries: [
    SettingsEntry(
      'profile.adult_content',
      about: 'profile.adult_content_desc',
      words: 'adult nsfw 18 mature hentai',
      topics: const ['adult'],
      shown: (s) => !s.kids && !s.store,
    ),
  ],
);

final List<SettingsPlace> settingsPlaces = [
  const SettingsPlace(
    'profile.language',
    about: 'profile.language_desc',
    icon: Icons.translate_rounded,
    open: openLanguagePage,
    words: 'translation locale english',
    topics: ['language'],
  ),
  const SettingsPlace(
    'onboarding.personalize_title',
    about: 'onboarding.personalize_subtitle',
    icon: Icons.auto_awesome_rounded,
    open: startPersonalize,
    words: 'taste genres import setup',
  ),
  SettingsPlace(
    'appearance.title',
    about: 'appearance.entry_subtitle',
    icon: Icons.palette_outlined,
    open: _route('/appearance'),
    file: '$_pages/appearance_page.dart',
    words: 'theme color colour look design',
    topics: const ['look'],
    entries: [
      const SettingsEntry(
        'home_rails.entry_title',
        about: 'home_rails.entry_subtitle',
        words: 'home rows sections order hide',
      ),
      const SettingsEntry(
        'nav_customize.entry_title',
        about: 'nav_customize.entry_subtitle',
        words: 'tab bar menu bottom order hide',
      ),
      const SettingsEntry(
        'appearance.section_accent',
        words: 'accent color colour theme',
        topics: ['look'],
      ),
      SettingsEntry(
        'appearance.material_you',
        about: 'appearance.material_you_desc',
        words: 'dynamic wallpaper color monet',
        topics: const ['look'],
        shown: (s) => s.systemAccent,
      ),
      const SettingsEntry(
        'appearance.darkness_black',
        about: 'appearance.darkness_black_desc',
        words: 'amoled oled dark night theme battery',
        topics: ['look'],
      ),
      const SettingsEntry(
        'appearance.winter_mode',
        about: 'appearance.winter_mode_desc',
        words: 'christmas new year holiday snow',
      ),
      SettingsEntry(
        'appearance.winter_snow',
        about: kStoreEdition
            ? 'edition.winter_snow_desc'
            : 'appearance.winter_snow_desc',
        words: 'snowflakes christmas',
        shown: (s) => s.winter && !s.tv,
      ),
      const SettingsEntry(
        'appearance.tint_nav',
        about: 'appearance.tint_nav_desc',
        words: 'tab bar color',
      ),
      const SettingsEntry(
        'profile.date_format',
        about: 'profile.date_format_desc',
        words: 'calendar day month year',
      ),
      const SettingsEntry(
        'appearance.shuffle',
        about: 'appearance.shuffle_desc',
        words: 'random color',
      ),
    ],
  ),
  SettingsPlace(
    'profile.nav_style',
    icon: Icons.view_week_rounded,
    open: _route('/navbar'),
    file: '$_pages/profile_page.appearance.dart',
    words: 'tab bar bottom menu glass solid classic',
    entries: [
      SettingsEntry(
        'profile.native_window_bar',
        about: 'profile.native_window_bar_subtitle',
        words: 'title bar frame',
        shown: (s) => s.desktop,
      ),
      SettingsEntry(
        'profile.nav_compact_scroll',
        about: 'profile.nav_compact_scroll_hint',
        words: 'tab bar shrink hide',
        shown: (s) => s.phone,
      ),
    ],
  ),
  SettingsPlace(
    'player.shortcuts_title',
    icon: Icons.keyboard_outlined,
    open: showShortcutsPanel,
    words: 'keyboard shortcut hotkey keys',
    shown: (s) => s.desktop,
  ),
  SettingsPlace(
    'profile.section_player',
    icon: Icons.play_circle_outline_rounded,
    open: _route('/player-settings'),
    file: '$_pages/player_settings_page.dart',
    words: 'playback video',
    entries: [
      SettingsEntry(
        'profile.player_engine_section',
        words: 'exoplayer mpv vlc external decoder codec',
        shown: (s) => s.engineChoice,
      ),
      SettingsEntry(
        'profile.ask_engine_on_play',
        about: 'profile.ask_engine_on_play_desc',
        words: 'engine external vlc mpv',
        shown: (s) => s.engineChoice,
      ),
      SettingsEntry(
        'profile.controls_style',
        words: 'liquid glass native apple buttons',
        shown: (s) => s.controlsStyle,
      ),
      const SettingsEntry(
        'profile.default_speed',
        about: 'profile.default_speed_desc',
        words: 'playback rate faster slower 1.5x 2x',
      ),
      const SettingsEntry(
        'profile.default_fit',
        about: 'profile.default_fit_desc',
        words: 'zoom crop stretch aspect ratio full screen',
      ),
      const SettingsEntry(
        'profile.preferred_quality',
        about: 'profile.preferred_quality_desc',
        words: 'resolution 1080p 720p 480p 4k data saver',
        topics: ['data'],
      ),
      const SettingsEntry(
        'profile.auto_next_episode',
        about: 'profile.auto_next_episode_desc',
        words: 'autoplay auto play binge',
        topics: ['next'],
      ),
      const SettingsEntry(
        'profile.start_paused',
        about: 'profile.start_paused_desc',
        words: 'autoplay pause',
      ),
      const SettingsEntry(
        'profile.keep_screen_on',
        about: 'profile.keep_screen_on_desc',
        words: 'sleep awake timeout wakelock',
      ),
      const SettingsEntry(
        'profile.auto_skip_intro',
        about: 'profile.auto_skip_intro_desc',
        words: 'opening ending op ed credits recap aniskip',
        topics: ['skip'],
      ),
      const SettingsEntry(
        'profile.reactions_overlay',
        about: 'profile.reactions_overlay_desc',
        words: 'emoji comments',
      ),
      const SettingsEntry(
        'profile.hide_spoilers',
        about: 'profile.hide_spoilers_desc',
        words: 'spoiler blur thumbnails',
      ),
      const SettingsEntry(
        'profile.incognito',
        about: 'profile.incognito_desc',
        words: 'private history hidden',
      ),
      const SettingsEntry(
        'profile.seek_step',
        about: 'profile.seek_step_desc',
        words: 'double tap forward rewind 10 seconds',
      ),
      const SettingsEntry(
        'profile.long_press_boost',
        about: 'profile.long_press_boost_desc',
        words: 'hold speed 2x fast',
      ),
      const SettingsEntry(
        'player.layout_title',
        about: 'player.layout_desc',
        words: 'buttons order hide',
      ),
      const SettingsEntry(
        'player.info_fields_title',
        about: 'player.info_fields_desc',
        words: 'stats bitrate codec',
      ),
      const SettingsEntry(
        'profile.brightness_gesture',
        about: 'profile.brightness_gesture_desc',
        words: 'swipe slide',
      ),
      const SettingsEntry(
        'profile.volume_gesture',
        about: 'profile.volume_gesture_desc',
        words: 'swipe slide sound',
      ),
      SettingsEntry(
        'profile.auto_pip',
        about: 'profile.auto_pip_desc',
        words: 'pip picture in picture background floating',
        topics: const ['pip'],
        shown: (s) => s.android && !s.tv,
      ),
      const SettingsEntry(
        'profile.hero_trailer',
        about: 'profile.hero_trailer_desc',
        words: 'preview teaser autoplay',
        shown: _notInStore,
      ),
      const SettingsEntry(
        'player.auto_translate',
        about: 'player.auto_translate_desc',
        words: 'subtitles captions ai',
        topics: ['subtitles', 'language'],
        shown: _notInStore,
      ),
      const SettingsEntry(
        'player.translate_to',
        words: 'subtitles captions language',
        topics: ['subtitles', 'language'],
        shown: _notInStore,
      ),
      const SettingsEntry(
        'player.subtitle_style',
        words: 'captions cc subs font size text',
        topics: ['subtitles'],
      ),
      const SettingsEntry(
        'player.edge',
        words: 'subtitles captions outline shadow',
        topics: ['subtitles'],
      ),
      const SettingsEntry(
        'player.position',
        words: 'subtitles captions higher lower',
        topics: ['subtitles'],
      ),
      const SettingsEntry(
        'player.bold',
        words: 'subtitles captions font',
        topics: ['subtitles'],
      ),
    ],
  ),
  settingsHome,
  SettingsPlace(
    'release_notify.settings_title',
    about: 'release_notify.settings_entry_subtitle',
    icon: Icons.notifications_rounded,
    open: _route('/notification-settings'),
    file:
        'lib/features/notifications/presentation/pages/notification_settings_page.dart',
    words: 'push alerts',
    topics: const ['alerts'],
    entries: [
      const SettingsEntry(
        'release_notify.master',
        about: 'release_notify.master_desc',
        words: 'push on off',
        topics: ['alerts'],
      ),
      const SettingsEntry(
        kStoreEdition
            ? 'release_notify.channel_releases'
            : 'release_notify.type_releases',
        about: 'release_notify.type_releases_desc',
        words: 'new episode chapter',
        topics: ['alerts'],
      ),
      const SettingsEntry(
        'release_notify.type_airing',
        about: 'release_notify.type_airing_desc',
        words: 'anilist schedule reminder',
        topics: ['alerts'],
      ),
      SettingsEntry(
        'release_notify.type_friends',
        about: 'release_notify.type_friends_desc',
        topics: const ['alerts'],
        shown: (s) => !s.ios,
      ),
      SettingsEntry(
        'release_notify.type_streak',
        about: 'release_notify.type_streak_desc',
        topics: const ['alerts'],
        shown: (s) => !s.ios,
      ),
      SettingsEntry(
        'release_notify.type_announcements',
        about: 'release_notify.type_announcements_desc',
        words: 'news',
        topics: const ['alerts'],
        shown: (s) => !s.ios,
      ),
      const SettingsEntry(
        'release_notify.quiet',
        about: 'release_notify.quiet_desc',
        words: 'do not disturb dnd night silent mute',
        topics: ['alerts'],
      ),
      SettingsEntry(
        'release_notify.quiet_from',
        words: 'quiet hours night',
        shown: (s) => s.quietHours,
      ),
      SettingsEntry(
        'release_notify.quiet_to',
        words: 'quiet hours morning',
        shown: (s) => s.quietHours,
      ),
      const SettingsEntry(
        'profile.library_update',
        about: 'profile.library_update_desc',
        words: 'check background interval refresh',
      ),
      const SettingsEntry(
        'release_notify.test',
        about: 'release_notify.test_desc',
        topics: ['alerts'],
      ),
    ],
  ),
  SettingsPlace(
    'automation.title',
    about: 'automation.entry_subtitle',
    icon: Icons.auto_mode_rounded,
    open: _route('/automation'),
    file:
        'lib/features/automation/presentation/pages/automation_settings_page.dart',
    entries: const [
      SettingsEntry(
        'automation.auto_download',
        about: 'automation.auto_download_desc',
        words: 'offline new episodes save',
      ),
      SettingsEntry(
        'automation.wifi_only',
        about: 'automation.wifi_only_desc',
        words: 'mobile data cellular download',
        topics: ['data'],
      ),
      SettingsEntry(
        'automation.keep_last',
        words: 'download limit episodes delete',
        topics: ['storage'],
      ),
      SettingsEntry(
        'automation.storage_cap',
        about: 'automation.storage_cap_desc',
        words: 'download limit space gb',
        topics: ['storage'],
      ),
      SettingsEntry(
        'automation.titles',
        about: 'automation.titles_desc',
        words: 'download',
      ),
      SettingsEntry(
        'automation.delete_watched',
        about: 'automation.delete_watched_desc',
        words: 'download remove clean space',
        topics: ['storage'],
      ),
      SettingsEntry(
        'automation.prefetch_episode',
        about: 'automation.prefetch_episode_desc',
        words: 'preload buffer autoplay',
        topics: ['next'],
      ),
      SettingsEntry(
        'automation.up_next_prompt',
        about: 'automation.up_next_prompt_desc',
        words: 'autoplay countdown credits',
        topics: ['next'],
      ),
      SettingsEntry(
        'automation.prefetch_chapter',
        about: 'automation.prefetch_chapter_desc',
        words: 'preload manga reader',
      ),
    ],
  ),
  SettingsPlace(
    'app_lock.app_lock',
    icon: Icons.lock_rounded,
    open: _route('/app-lock-settings'),
    file:
        'lib/features/app_lock/presentation/pages/app_lock_settings_page.dart',
    words: 'password passcode pin security fingerprint face id',
    topics: const ['lock'],
    entries: [
      const SettingsEntry(
        'app_lock.enable',
        words: 'password passcode pin',
        topics: ['lock'],
      ),
      SettingsEntry(
        'app_lock.change_pin',
        words: 'password passcode',
        topics: const ['lock'],
        shown: (s) => s.lock,
      ),
      SettingsEntry(
        'app_lock.biometric',
        words: 'fingerprint face id touch id',
        topics: const ['lock'],
        shown: (s) => s.lock && s.phone,
      ),
      const SettingsEntry(
        'app_lock.private_always_ask',
        about: 'app_lock.private_always_ask_hint',
        words: 'private list hidden',
        topics: ['lock'],
      ),
    ],
  ),
  SettingsPlace(
    'social.privacy_title',
    about: 'social.privacy_entry_subtitle',
    icon: Icons.shield_outlined,
    open: _route('/friends/privacy'),
    file: 'lib/features/social/presentation/pages/social_privacy_page.dart',
    words: 'privacy account',
    shown: (s) => s.signedIn && !s.kids,
    entries: const [
      SettingsEntry('social.share_title', words: 'activity friends feed'),
      SettingsEntry(
        'social.my_activity',
        about: 'social.my_activity_desc',
        words: 'friends feed',
      ),
      SettingsEntry('social.visibility_title', words: 'public private'),
      SettingsEntry('social.requests_title', words: 'friend request'),
      SettingsEntry('social.blocked_title', words: 'block ban user'),
    ],
  ),
  SettingsPlace(
    'backup.title',
    icon: Icons.backup_outlined,
    open: _route('/backup'),
    file: '$_pages/backup_page.dart',
    words: 'transfer new phone',
    topics: const ['backup'],
    entries: const [
      SettingsEntry(
        'backup.export',
        about: 'backup.export_desc',
        words: 'save file',
        topics: ['backup'],
      ),
      SettingsEntry(
        'backup.restore',
        about: 'backup.restore_desc',
        words: 'import file',
        topics: ['backup'],
      ),
    ],
  ),
  for (final (about, shown) in <(String, SettingShown)>[
    ('profile.connections_subtitle', _notInStore),
    ('anilist.connect_tagline', (s) => s.store),
  ])
    SettingsPlace(
      'profile.connections',
      about: about,
      icon: Icons.link_rounded,
      open: _route('/profile/connections'),
      file: '$_pages/profile_connections_page.dart',
      under: 'profile.title',
      words: 'accounts link sync',
      shown: shown,
    ),
  SettingsPlace(
    'profile.trackers',
    about: 'anilist.connect_tagline',
    icon: Icons.sync_rounded,
    open: _route('/connections'),
    under: 'profile.connections',
    words: 'anilist mal myanimelist trakt sync',
  ),
  SettingsPlace(
    'discord.title',
    icon: Icons.discord_rounded,
    open: _route('/discord'),
    file: '$_pages/discord_settings_page.dart',
    under: 'profile.connections',
    words: 'rich presence status',
    shown: _notInStore,
    entries: const [
      SettingsEntry('discord.enable', words: 'rich presence status activity'),
    ],
  ),
  SettingsPlace(
    'link_tv.title',
    about: 'link_tv.tile_subtitle',
    icon: Icons.cast_connected_rounded,
    open: _route('/link-tv'),
    under: 'profile.connections',
    words: 'television pair code',
    shown: (s) => s.signedIn && !s.store,
  ),
  for (final (title, shown) in <(String, SettingShown)>[
    ('profile.share_sources_desktop', (s) => s.hostsExtensions),
    ('ios.sources_title', (s) => s.ios && !s.store),
    (
      'profile.desktop_sources',
      (s) => !s.hostsExtensions && !s.ios && !s.store,
    ),
  ])
    SettingsPlace(
      title,
      icon: Icons.devices_rounded,
      open: _route('/desktop-share'),
      under: 'profile.connections',
      words: 'computer pc mac windows android bridge',
      topics: const ['sources'],
      shown: shown,
    ),
  SettingsPlace(
    'profile.sources_title',
    about: 'source_manager.profile_hint',
    icon: Icons.extension_outlined,
    open: _route('/sources'),
    under: 'profile.title',
    words: 'provider server website',
    fullWords: 'extension',
    topics: const ['sources'],
  ),
  SettingsPlace(
    'profile.sources_title',
    icon: Icons.extension_outlined,
    open: (context) => Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const SourcesPage())),
    file: '$_pages/sources_page.dart',
    under: 'profile.title',
    listed: false,
    entries: [
      const SettingsEntry(
        'profile.provider',
        words: 'source server change',
        topics: ['sources'],
      ),
      const SettingsEntry(
        'ext.add_source',
        words: 'extension repo install',
        topics: ['sources'],
        shown: _notInStore,
      ),
      SettingsEntry(
        'profile.cloudstream_sources',
        words: 'extension plugin repo',
        topics: const ['sources'],
        shown: (s) => s.hostsExtensions,
      ),
      SettingsEntry(
        'profile.aniyomi_sources',
        words: 'extension anime repo tachiyomi',
        topics: const ['sources'],
        shown: (s) => s.hostsExtensions,
      ),
      SettingsEntry(
        'manga.sources_title',
        words: 'extension mihon tachiyomi repo',
        topics: const ['sources'],
        shown: (s) => s.hostsExtensions,
      ),
      SettingsEntry(
        'profile.mangayomi_sources',
        words: 'extension repo',
        topics: const ['sources'],
        shown: (s) => s.mangayomi,
      ),
      SettingsEntry(
        'zangetsu.title',
        about: 'zangetsu.row_subtitle',
        words: 'extension repo javascript',
        topics: const ['sources'],
        shown: (s) => s.jsSources,
      ),
      SettingsEntry(
        'settings.dns_title',
        about: 'settings.dns_subtitle',
        words: 'cloudflare adguard google blocked vpn doh',
        shown: (s) => s.sourceDns,
      ),
    ],
  ),
  const SettingsPlace(
    'jellyfin.row_title',
    about: 'jellyfin.row_subtitle',
    icon: Icons.dns_outlined,
    open: JellyfinServersPage.open,
    under: 'profile.sources_title',
    words: 'home media server nas plex emby',
    topics: ['sources'],
  ),
  if (!kStoreEdition)
    const SettingsPlace(
      'stremio.row_title',
      about: 'stremio.row_subtitle',
      icon: Icons.extension_outlined,
      open: StremioAddonsPage.open,
      under: 'profile.sources_title',
      words: 'stremio addon torrentio',
      topics: ['sources'],
      shown: _notInStore,
    ),
  SettingsPlace(
    'profile.downloads',
    icon: Icons.download_rounded,
    open: _route('/downloads'),
    file: 'lib/features/download/presentation/pages/downloads_page.dart',
    under: 'profile.title',
    words: 'offline',
    topics: const ['storage'],
    entries: const [
      SettingsEntry(
        'downloads.wifi_only',
        about: 'downloads.wifi_only_desc',
        words: 'mobile data cellular',
        topics: ['data'],
      ),
      SettingsEntry(
        'downloads.cooldown',
        about: 'downloads.cooldown_desc',
        words: 'delay wait limit',
        shown: _notInStore,
      ),
    ],
  ),
  SettingsPlace(
    'profiles.manage',
    about: 'profiles.manage_subtitle',
    icon: Icons.switch_account_rounded,
    open: _route('/profiles/manage'),
    file: 'lib/features/profiles/presentation/pages/manage_profiles_page.dart',
    under: 'profile.title',
    words: 'kids family children who is watching',
    shown: (s) => s.managesProfiles,
    entries: const [
      SettingsEntry(
        'profiles.ask_on_launch',
        about: 'profiles.ask_on_launch_desc',
        words: 'who is watching start',
      ),
    ],
  ),
  SettingsPlace(
    'profile.help',
    about: 'support.entry_subtitle',
    icon: Icons.support_agent_rounded,
    open: _route('/support'),
    under: 'profile.title',
    words: 'bug report contact feedback question',
  ),
  SettingsPlace(
    'profile.about',
    icon: Icons.info_outline_rounded,
    open: _route('/about'),
    file: '$_pages/about_page.dart',
    under: 'profile.title',
    words: 'version developer licence license',
    fullWords: 'update telegram',
    entries: const [
      SettingsEntry('profile.privacy_policy', words: 'data legal gdpr'),
      SettingsEntry('profile.terms', words: 'legal rules agreement'),
    ],
  ),
];

/// One line of the results: a row and the page it is on, or the page itself.
class SettingsHit {
  const SettingsHit(this.place, [this.entry]);

  final SettingsPlace place;
  final SettingsEntry? entry;

  SettingsEntry get _what => entry ?? place;

  String get title => settingLabel(_what.title.tr());

  /// "Settings › Player".
  String get path => [
    place.under,
    if (entry != null && place.title != place.under) place.title,
  ].map((k) => settingLabel(k.tr())).join(' › ');
}

/// Section headings are written in capitals in most languages, which is right
/// above a card and wrong in a list of names.
String settingLabel(String text) {
  if (text.length < 4 ||
      text != text.toUpperCase() ||
      text == text.toLowerCase()) {
    return text;
  }
  // A dotted capital I is only Turkish, where the plain one lowers to "ı".
  final cased = text.contains('İ') ? text.replaceAll('I', 'ı') : text;
  final lower = cased.toLowerCase().replaceAll('\u0307', '');
  return text.characters.first + lower.characters.skip(1).string;
}

List<SettingsHit> searchSettings(String query, SettingsScope scope) {
  final q = searchFold(query);
  if (q.isEmpty) return const [];
  final found = <(int, SettingsHit)>[];

  void consider(SettingsHit hit) {
    final what = hit._what;
    if (!what.shown(scope)) return;
    final title = searchFold(what.title.tr());
    final all = searchFold(
      [
        title,
        what.about?.tr() ?? '',
        what.words,
        if (!scope.store) what.fullWords,
        for (final t in what.topics)
          if (t != 'sources' || !scope.store) 'settings_search.words_$t'.tr(),
      ].join(' '),
    );
    if (title.startsWith(q)) {
      found.add((0, hit));
    } else if (searchFoldMatches(title, q)) {
      found.add((1, hit));
    } else if (searchFoldMatches(all, q) ||
        hit.entry != null && _narrowedByPage(hit, all, q)) {
      found.add((2, hit));
    }
  }

  for (final place in settingsPlaces) {
    if (!place.shown(scope)) continue;
    if (place.listed) consider(SettingsHit(place));
    for (final entry in place.entries) {
      consider(SettingsHit(place, entry));
    }
  }
  return [
    for (final rank in const [0, 1, 2])
      for (final (r, hit) in found)
        if (r == rank) hit,
  ];
}

/// "player speed": one word is the page, the other is the row. The page alone
/// is not enough, or its name would list everything on it.
bool _narrowedByPage(SettingsHit hit, String row, String query) {
  final page = searchFold(hit.place.title.tr());
  return searchFoldMatches('$page $row', query) &&
      query.split(' ').any((word) => searchFoldMatches(row, word));
}
