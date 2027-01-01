import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/network/edition_interceptor.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/player/download_media_probe.dart';
import 'package:soplay/features/detail/data/tmdb_relations.dart';
import 'package:soplay/features/detail/data/title_relations.dart';
import 'package:soplay/features/detail/data/title_synopsis.dart';
import 'package:soplay/features/detail/domain/services/prepared_stream.dart';
import 'package:soplay/features/detail/domain/entities/extractor_config_entity.dart';
import 'package:soplay/features/detail/domain/entities/media_resolve_entity.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:soplay/core/cloudstream/cloudstream_channel.dart';
import 'package:soplay/core/aniyomi/aniyomi_channel.dart';
import 'package:soplay/core/manga/manga_channel.dart';
import 'package:soplay/core/system/platform_utils.dart'
    show hasFirebase, isTvPlatform;
import 'package:soplay/features/onboarding/data/genre_catalog.dart';
import 'package:soplay/features/onboarding/data/onboarding_store.dart';
import 'package:soplay/features/onboarding/data/picked_for_you.dart';
import 'package:soplay/features/onboarding/data/tv_pairing_service.dart';
import 'package:soplay/features/onboarding/presentation/controllers/onboarding_controller.dart';

import 'package:soplay/features/watch_services/data/datasources/watch_services_data_source.dart';
import 'package:soplay/features/watch_services/data/repositories/watch_services_repository_imp.dart';
import 'package:soplay/features/watch_services/domain/repositories/watch_services_repository.dart';
import 'package:soplay/features/watch_services/domain/usecase/watch_services_usecase.dart';
import 'package:soplay/features/watch_services/presentation/bloc/watch_services/watch_services_bloc.dart';
import 'package:soplay/features/detail/domain/services/catalogue_resolver.dart';
import 'package:soplay/features/detail/domain/services/record_memo.dart';
import 'package:soplay/features/detail/domain/services/saved_title_mover.dart';
import 'package:dio/dio.dart';
import 'package:soplay/features/tracker/data/follow_sync_remote_data_source.dart';
import 'package:soplay/features/tracker/data/follow_sync_service.dart';
import 'package:soplay/features/tracker/data/release_feed_store.dart';
import 'package:soplay/features/tracker/data/release_watch.dart';
import 'package:flutter/foundation.dart';
import 'package:get_it/get_it.dart';
import 'package:soplay/core/deeplink/deeplink_service.dart';
import 'package:soplay/core/js/dart_fetch.dart';
import 'package:soplay/core/js/extractor_cache.dart';
import 'package:soplay/core/js/extractor_remote.dart';
import 'package:soplay/core/js/js_runtime_service.dart';
import 'package:soplay/core/js/provider_registry.dart';
import 'package:soplay/core/extractor/extractor_runner.dart';
import 'package:soplay/core/extractor/provider_manager.dart';
import 'package:soplay/core/network/auth_interceptor.dart';
import 'package:soplay/core/network/token_refresher.dart';
import 'package:soplay/core/network/cf_bypass_interceptor.dart';
import 'package:soplay/core/network/cf_bypass_service.dart';
import 'package:soplay/core/network/connection_watch.dart';
import 'package:soplay/core/network/dio_client.dart';
import 'package:soplay/core/network/logging_interceptor.dart';
import 'package:soplay/core/network/no_internet_interceptor.dart';
import 'package:soplay/core/network/provider_interceptor.dart';
import 'package:soplay/core/player/local_hls_proxy.dart';
import 'package:soplay/core/player/download_server.dart';
import 'package:soplay/core/player/range_relay.dart';
import 'package:soplay/core/player/webview_stream_extractor.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/discord/discord_presence_service.dart';
import 'package:soplay/core/trailer/trailer_service.dart';
import 'package:soplay/core/theme/theme_controller.dart';
import 'package:soplay/features/anilist/data/airing_reminders.dart';
import 'package:soplay/features/live_tv/data/live_tv_service.dart';
import 'package:soplay/features/remote/data/remote_control_service.dart';
import 'package:soplay/features/streak/data/streak_remote_data_source.dart';
import 'package:soplay/features/streak/data/streak_service.dart';
import 'package:soplay/features/watch_party/data/watch_party_remote_data_source.dart';
import 'package:soplay/features/watch_party/data/watch_party_service.dart';
import 'package:soplay/features/watch_party/domain/pending_party_code.dart';
import 'package:hive_flutter/hive_flutter.dart' show Hive;
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/features/download/data/datasources/download_local_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_native_data_source.dart';
import 'package:soplay/features/download/data/datasources/download_transfer_data_source.dart';
import 'package:soplay/features/download/data/repositories/download_repository_impl.dart';
import 'package:soplay/features/download/data/subtitle_sidecar.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:soplay/features/download/data/download_batch_queue.dart';
import 'package:soplay/features/download/data/offline_title_store.dart';
import 'package:soplay/features/download/data/relink_progress_migrator.dart';
import 'package:soplay/features/download/data/storage/download_storage.dart';
import 'package:soplay/features/download/domain/repositories/download_repository.dart';
import 'package:soplay/features/download/domain/repositories/offline_title_repository.dart';
import 'package:soplay/features/download/domain/usecases/control_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/download_location_usecase.dart';
import 'package:soplay/features/download/domain/usecases/download_storage_usecase.dart';
import 'package:soplay/features/download/domain/usecases/download_request_builder.dart';
import 'package:soplay/features/download/domain/usecases/enqueue_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/export_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/get_downloads_usecase.dart';
import 'package:soplay/features/download/domain/usecases/relink_downloads_usecase.dart';
import 'package:soplay/features/download/domain/usecases/remove_download_usecase.dart';
import 'package:soplay/features/download/domain/usecases/verify_downloads_usecase.dart';
import 'package:soplay/features/history/data/history_service.dart';
import 'package:soplay/features/history/data/history_sync_remote_data_source.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/core/network/profile_interceptor.dart';
import 'package:soplay/core/storage/profile_storage.dart';
import 'package:soplay/features/profiles/data/profile_pin_store.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';
import 'package:soplay/features/profiles/data/profiles_remote_data_source.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/mal/data/mal_service.dart';
import 'package:soplay/features/mal/data/mal_tracker.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/anilist/data/anilist_tracker.dart';
import 'package:soplay/features/tonight/data/tonight_pool.dart';
import 'package:soplay/features/tonight/data/tonight_store.dart';
import 'package:soplay/features/tracker/data/tracker_outbox.dart';
import 'package:soplay/features/detail/data/aniskip_service.dart';
import 'package:soplay/features/profile/data/backup_service.dart';
import 'package:soplay/features/profile/data/contributors_service.dart';
import 'package:soplay/features/detail/domain/services/alternate_source_service.dart';
import 'package:soplay/features/profile/domain/services/provider_probe.dart';
import 'package:soplay/features/archive/data/archive_bridge.dart';
import 'package:soplay/features/auth/data/services/google_auth_service.dart';
import 'package:soplay/features/auth/domain/usecases/forgot_password_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/google_login_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/register_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/resend_otp_usecase.dart';
import 'package:soplay/features/auth/domain/usecases/verify_otp_usecase.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_bloc.dart';
import 'package:soplay/features/auth/presentation/bloc/auth_event.dart';
import 'package:soplay/features/app_lock/data/datasources/app_lock_local_data_source.dart';
import 'package:soplay/features/app_lock/data/pin_secrets.dart';
import 'package:soplay/features/app_lock/data/repositories/app_lock_repository_impl.dart';
import 'package:soplay/features/app_lock/domain/repositories/app_lock_repository.dart';
import 'package:soplay/features/app_lock/presentation/app_lock_gate.dart';
import 'package:soplay/features/app_updater/data/datasources/app_updater_data_source.dart';
import 'package:soplay/features/app_updater/data/repositories/app_updater_repository_impl.dart';
import 'package:soplay/features/app_updater/domain/repositories/app_updater_repository.dart';
import 'package:soplay/features/app_updater/presentation/services/update_checker.dart';
import 'package:soplay/features/banners/data/datasources/banners_data_source.dart';
import 'package:soplay/features/banners/data/repositories/banners_repository_impl.dart';
import 'package:soplay/features/banners/domain/repositories/banners_repository.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:soplay/features/comments/data/datasources/comments_data_source.dart';
import 'package:soplay/features/comments/data/datasources/timed_reactions_data_source.dart';
import 'package:soplay/features/comments/data/repositories/comments_repository_impl.dart';
import 'package:soplay/features/comments/domain/repositories/comments_repository.dart';
import 'package:soplay/features/comments/presentation/blocs/comments_bloc/comments_bloc.dart';
import 'package:soplay/features/notifications/data/datasources/notifications_data_source.dart';
import 'package:soplay/features/notifications/data/repositories/notifications_repository_impl.dart';
import 'package:soplay/features/notifications/data/services/notification_service.dart';
import 'package:soplay/features/notifications/domain/repositories/notifications_repository.dart';
import 'package:soplay/features/notifications/presentation/bloc/notifications_bloc.dart';
import 'package:soplay/features/extensions/data/catalog_repository.dart';
import 'package:soplay/features/extensions/data/extension_repo_repository.dart';
import 'package:soplay/features/extensions/data/mangayomi_bridge.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_api.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_bridge.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_reporter.dart';
import 'package:soplay/features/jellyfin/data/jellyfin_server_store.dart';
import 'package:soplay/features/extensions/data/mangayomi_repo_store.dart';
import 'package:soplay/features/extensions/data/zangetsu_repo_store.dart';
import 'package:soplay/features/sources/data/source_browse_repository.dart';
import 'package:soplay/features/sources/data/source_check_store.dart';
import 'package:soplay/features/sources/domain/source_check_service.dart';
import 'package:soplay/features/extensions/data/mangayomi_runtime.dart';
import 'package:soplay/features/reports/data/datasources/reports_data_source.dart';
import 'package:soplay/features/reports/data/repositories/reports_repository_impl.dart';
import 'package:soplay/features/reports/domain/repositories/reports_repository.dart';
import 'package:soplay/features/support/data/support_repository.dart';
import 'package:soplay/features/detail/data/datasources/detail_data_source.dart';
import 'package:soplay/features/detail/data/repositories/detail_repository_impl.dart';
import 'package:soplay/features/detail/domain/repositories/detail_repository.dart';
import 'package:soplay/features/detail/data/watched_episodes.dart';
import 'package:soplay/features/tracker/data/marked_episodes_report.dart';
import 'package:soplay/features/detail/domain/usecases/get_detail_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/get_episodes_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/get_pages_usecase.dart';
import 'package:soplay/features/detail/domain/usecases/resolve_media_usecase.dart';
import 'package:soplay/features/detail/presentation/blocs/detail_bloc/detail_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/episodes_bloc/episodes_bloc.dart';
import 'package:soplay/features/home/data/datasources/home_data_source.dart';
import 'package:soplay/features/home/data/repositories/home_repository_imp.dart';
import 'package:soplay/features/home/domain/repositories/home_repository.dart';
import 'package:soplay/features/home/domain/usecase/view_all_usecase.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/view_all/view_all_bloc.dart';
import 'package:soplay/features/profile/data/datasources/provider_data_source.dart';
import 'package:soplay/features/profile/data/repositories/provider_repository_impl.dart';
import 'package:soplay/features/profile/domain/repositories/provider_repository.dart';
import 'package:soplay/features/profile/domain/usecases/get_providers_usecase.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/core/analytics/analytics.dart';
import 'package:soplay/core/diagnostics/player_log.dart';
import 'package:soplay/features/anilist/data/anilist_api.dart';
import 'package:soplay/features/anilist/domain/entities/anilist_entities.dart';
import 'package:soplay/features/search/data/datasources/search_data_source.dart';
import 'package:soplay/features/search/data/title_suggestion_service.dart';
import 'package:soplay/features/search/data/repositories/search_repository_imp.dart';
import 'package:soplay/features/search/data/source_health_store.dart';
import 'package:soplay/features/search/domain/services/cross_search_engine.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/core/extensions/provider_media_kind.dart';
import 'package:soplay/core/player/source_ladder.dart';
import 'package:soplay/core/torrent/torrent_engine.dart';
import 'package:soplay/features/automation/data/auto_download_service.dart';
import 'package:soplay/features/automation/data/automation_settings.dart';
import 'package:soplay/features/automation/data/download_watched.dart';
import 'package:soplay/features/manga/data/chapter_read_store.dart';
import 'package:soplay/features/tracker/data/follow_service.dart';
import 'package:soplay/features/tracker/data/library_update_scheduler.dart';
import 'package:soplay/features/trakt/data/trakt_link_store.dart';
import 'package:soplay/features/trakt/data/trakt_service.dart';
import 'package:soplay/features/trakt/data/trakt_tracker.dart';
import 'package:soplay/features/search/domain/repositories/search_repository.dart';
import 'package:soplay/features/search/domain/usecases/genre_usecase.dart';
import 'package:soplay/features/search/domain/usecases/search_usecase.dart';
import 'package:soplay/features/shorts/data/datasources/shorts_remote_data_source.dart';
import 'package:soplay/features/shorts/data/repositories/shorts_repository_impl.dart';
import 'package:soplay/features/shorts/domain/repositories/shorts_repository.dart';
import 'package:soplay/features/shorts/domain/usecases/get_short_usecase.dart';
import 'package:soplay/features/shorts/domain/usecases/get_shorts_usecase.dart';
import 'package:soplay/features/shorts/domain/usecases/increase_short_view_usecase.dart';
import 'package:soplay/features/shorts/domain/usecases/toggle_short_like_usecase.dart';
import 'package:soplay/features/shorts/presentation/bloc/shorts_bloc.dart';
import 'package:soplay/features/recap/data/recap_remote_data_source.dart';
import 'package:soplay/features/trivia/data/datasources/trivia_remote_data_source.dart';
import 'package:soplay/features/trivia/data/repositories/trivia_repository_impl.dart';
import 'package:soplay/features/trivia/domain/repositories/trivia_repository.dart';
import 'package:soplay/features/trivia/domain/usecases/complete_round_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/create_challenge_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/create_round_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/get_actor_profile_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/get_challenge_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/get_leaderboard_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/get_popular_cast_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/get_top_fans_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/join_challenge_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/resume_round_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/search_cast_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/start_clip_usecase.dart';
import 'package:soplay/features/trivia/domain/usecases/submit_answer_usecase.dart';
import 'package:soplay/features/trivia/presentation/bloc/cast/cast_bloc.dart';
import 'package:soplay/features/trivia/presentation/bloc/challenge/challenge_bloc.dart';
import 'package:soplay/features/trivia/presentation/bloc/game/game_bloc.dart';
import 'package:soplay/features/trivia/presentation/bloc/hub/trivia_hub_bloc.dart';
import 'package:soplay/features/trivia/presentation/bloc/leaderboard/leaderboard_bloc.dart';
import 'package:soplay/features/trivia/presentation/bloc/topfans/top_fans_bloc.dart';
import 'package:soplay/features/detail/presentation/blocs/favorite_bloc/favorite_bloc.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/list_folders_remote_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_remote_data_source.dart';
import 'package:soplay/features/user_lists/data/datasources/user_lists_remote_data_source.dart';
import 'package:soplay/features/user_lists/data/repositories/user_lists_repository_impl.dart';
import 'package:soplay/features/user_lists/domain/repositories/user_lists_repository.dart';
import 'package:soplay/features/my_list/data/list_folder_sync.dart';
import 'package:soplay/features/my_list/data/private_list_service.dart';
import 'package:soplay/features/private_list/data/private_mover.dart';
import 'package:soplay/features/my_list/data/repositories/my_list_repository_impl.dart';
import 'package:soplay/features/my_list/domain/repositories/my_list_repository.dart';
import 'package:soplay/features/my_list/domain/usecases/add_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/get_favorites_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/remove_favorite_usecase.dart';
import 'package:soplay/features/my_list/domain/usecases/sync_favorites_usecase.dart';
import 'package:soplay/features/manga/data/tts/flutter_tts_engine.dart';
import 'package:soplay/features/manga/data/tts/tts_engine.dart';
import 'package:soplay/features/search/presentation/blocs/search_bloc.dart';

import '../../features/auth/data/datasources/auth_remote_data_source.dart';
import '../../features/link_tv/data/datasources/link_tv_remote_data_source.dart';
import '../../features/link_tv/data/repositories/link_tv_repository_impl.dart';
import '../../features/link_tv/domain/repositories/link_tv_repository.dart';
import '../../features/auth/data/repositories/auth_repository_impl.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';
import '../../features/auth/domain/usecases/login_usecase.dart';
import '../../features/home/domain/usecase/home_usecase.dart';
import '../navigation/nav_controller.dart';
import 'package:soplay/features/social/data/social_remote_data_source.dart';
import 'package:soplay/features/social/data/social_service.dart';
import 'package:soplay/features/achievements/data/achievements_remote_data_source.dart';
import 'package:soplay/features/achievements/data/achievements_service.dart';
import 'package:soplay/features/achievements/domain/achievements.dart';
import 'package:soplay/features/progress/data/progress_remote_data_source.dart';
import 'package:soplay/features/progress/data/progress_service.dart';
import 'package:soplay/features/progress/data/watch_time_uploader.dart';
import 'package:soplay/features/home_widget/home_widget_sync.dart';
import 'package:soplay/features/stremio/data/stremio_addon_store.dart';
import 'package:soplay/features/stremio/data/stremio_bridge.dart';
import 'package:soplay/features/stremio/data/stremio_client.dart';
import 'package:soplay/features/stremio/domain/stremio_addon.dart';
import 'package:soplay/features/stremio/domain/stremio_urls.dart';

final getIt = GetIt.instance;

/// Of [providers], the ones whose source is installed here.
Future<Set<String>> _installedSources(Set<String> providers) =>
    HomeWidgetSync.installedOf(
      providers,
      mangayomi: (p) => getIt<MangayomiBridge>().store.sourceById(p) != null,
      host: (prefix, ids) => switch (prefix) {
        'mn:' => MangaChannel.installed(ids),
        'an:' => AniyomiChannel.installed(ids),
        _ => CloudStreamChannel.installed(ids),
      },
    );

Future<void> configureDependencies() async {
  getIt.registerSingleton<DeeplinkService>(DeeplinkService());
  getIt.registerSingleton<HiveService>(HiveService());
  // Eager, and immediately after Hive: the constructor reads the stored accent
  // and AMOLED preference and installs the palette synchronously, so the first
  // frame after runApp() is already painted in the user's colours instead of
  // flashing the default red.
  getIt.registerSingleton<ThemeController>(
    ThemeController(getIt<HiveService>()),
  );
  // Everything that asks AniList directly follows the 18+ setting.
  AnilistApi.allowAdult = () => getIt<HiveService>().showAdultContent;
  // Material You, asked for rather than awaited: it is a trip over a platform
  // channel, and the first frame is already painted in the colour the
  // wallpaper had last time.
  unawaited(getIt<ThemeController>().loadSystemAccent());
  getIt.registerSingleton<HistoryService>(HistoryService());
  getIt.registerSingleton<MomentsService>(MomentsService());
  // Downloads. The repository owns the queue, the filesystem and whichever of
  // the two transfer engines this platform uses; everything above it sees use
  // cases. `initialize()` is deliberately NOT awaited here — it resolves the
  // storage root and re-verifies every row against the disk, and a startup
  // that blocks on a filesystem sweep is a startup that stutters. main() kicks
  // it off, and every entry point on the repository awaits it itself.
  getIt.registerSingleton<DownloadStorage>(DownloadStorage());
  getIt.registerSingleton<DownloadLocalDataSource>(DownloadLocalDataSource());
  getIt.registerSingleton<DownloadNativeDataSource>(
    const DownloadNativeDataSource(),
  );
  getIt.registerSingleton<DownloadTransferDataSource>(
    DownloadTransferDataSource(),
  );
  getIt.registerSingleton<SubtitleSidecar>(SubtitleSidecar());
  getIt.registerSingleton<DownloadRepository>(
    DownloadRepositoryImpl(
      local: getIt<DownloadLocalDataSource>(),
      storage: getIt<DownloadStorage>(),
      native: getIt<DownloadNativeDataSource>(),
      transfer: getIt<DownloadTransferDataSource>(),
      hive: getIt<HiveService>(),
      subtitles: getIt<SubtitleSidecar>(),
      shownPicture: (url) async {
        try {
          final kept = await DefaultCacheManager().getFileFromCache(url);
          return await kept?.file.readAsBytes();
        } catch (_) {
          return null;
        }
      },
    ),
  );
  getIt.registerLazySingleton<EnqueueDownloadUseCase>(
    () => EnqueueDownloadUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<GetDownloadsUseCase>(
    () => GetDownloadsUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<ControlDownloadUseCase>(
    () => ControlDownloadUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<RemoveDownloadUseCase>(
    () => RemoveDownloadUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<VerifyDownloadsUseCase>(
    () => VerifyDownloadsUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<DownloadStorageUseCase>(
    () => DownloadStorageUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<ExportDownloadUseCase>(
    () => ExportDownloadUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerLazySingleton<DownloadLocationUseCase>(
    () => DownloadLocationUseCase(getIt<DownloadRepository>()),
  );
  getIt.registerSingleton<OfflineTitleRepository>(
    OfflineTitleStore()..attach(
      rows: getIt<DownloadRepository>().items,
      revision: getIt<DownloadRepository>().revision,
    ),
  );
  getIt.registerLazySingleton<RelinkDownloadsUseCase>(
    () => RelinkDownloadsUseCase(
      downloads: getIt<DownloadRepository>(),
      titles: getIt<OfflineTitleRepository>(),
      migrateProgress: RelinkProgressMigrator(
        history: getIt<HistoryService>(),
      ).call,
    ),
  );
  // Lazy: a session that never opens a detail page never constructs the
  // YouTube client, and constructing one opens an HTTP client of its own.
  getIt.registerLazySingleton<TrailerService>(() => TrailerService());
  // Lazy and inert until switched on: constructing it opens nothing and
  // connects to nothing.
  getIt.registerLazySingleton<DiscordPresenceService>(
    () => DiscordPresenceService(),
  );

  final dio = DioClient.instance;
  if (kStoreEdition) dio.interceptors.add(EditionInterceptor());
  dio.interceptors.add(ProviderInterceptor(hiveService: getIt<HiveService>()));
  dio.interceptors.add(
    ProfileInterceptor(
      onStaleProfile: () {
        if (getIt.isRegistered<ProfileSession>()) {
          unawaited(getIt<ProfileSession>().refresh());
        }
      },
    ),
  );
  // Debug builds only. `debugPrint` is not stripped from release builds, and
  // this logs every request with its query string — search terms, content
  // urls — into logcat, where other tooling on the device can read it.
  if (kDebugMode) dio.interceptors.add(LoggingInterceptor());
  dio.interceptors.add(NoInternetInterceptor());
  dio.interceptors.add(
    AuthInterceptor(
      hiveService: getIt<HiveService>(),
      dio: dio,
      onSessionExpired: () {
        if (getIt.isRegistered<AuthBloc>()) {
          getIt<AuthBloc>().add(const AuthSessionExpired());
        }
      },
    ),
  );
  getIt.registerSingleton<CfBypassService>(CfBypassService());
  if (!kStoreEdition) {
    dio.interceptors.add(
      CfBypassInterceptor(dio: dio, service: getIt<CfBypassService>()),
    );
  }
  getIt.registerSingleton<Dio>(dio);

  // Watch history sync. Registered after Dio because it rides the authenticated
  // client: the bearer token and its silent refresh come from the existing
  // interceptor rather than being re-implemented here.
  getIt.registerSingleton<HistorySyncRemoteDataSource>(
    HistorySyncRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<AchievementsService>(
    AchievementsService(
      remote: AchievementsRemoteDataSource(dio: getIt<Dio>()),
      hive: getIt<HiveService>(),
    ),
  );
  final progressRemote = ProgressRemoteDataSource(dio: getIt<Dio>());
  getIt.registerSingleton<ProgressService>(
    ProgressService(remote: progressRemote, hive: getIt<HiveService>()),
  );
  getIt.registerSingleton<WatchTimeUploader>(
    WatchTimeUploader(
      remote: progressRemote,
      hive: getIt<HiveService>(),
      progress: getIt<ProgressService>(),
    )..start(),
  );
  getIt.registerSingleton<HistorySyncService>(
    HistorySyncService(
      remote: getIt<HistorySyncRemoteDataSource>(),
      local: getIt<HistoryService>(),
      onAchievements: getIt<AchievementsService>().celebrate,
    ),
  );
  getIt.registerSingleton<ProfilesRemoteDataSource>(
    ProfilesRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<DeviceBiometrics>(DeviceBiometrics());
  getIt.registerSingleton<ProfileSession>(
    ProfileSession(
      remote: getIt<ProfilesRemoteDataSource>(),
      isLoggedIn: () => getIt<HiveService>().isLoggedIn,
      pins: ProfilePinStore(biometrics: getIt<DeviceBiometrics>()),
      accountId: () => getIt<HiveService>().getUser()?.id,
      // The corner player first: closing it saves its history, which has to
      // land in the profile it was watched in, before the sync settles.
      beforeSwitch: () async {
        await PlayerDock.instance.close();
        await getIt<WatchTimeUploader>().flush();
        await getIt<HistorySyncService>().settle();
      },
      onScopeChanged: _onProfileScopeChanged,
    ),
  );

  // AniList. Rides the authenticated backend client because the link lives on
  // the Sozo account — the client secret stays on the server, and a TV signed
  // into the same account inherits the connection without its own sign-in.
  getIt.registerLazySingleton<AiringReminders>(
    () => AiringReminders(
      notifications: getIt<NotificationService>(),
      hive: getIt<HiveService>(),
    ),
  );
  getIt.registerLazySingleton<LiveTvService>(
    () => LiveTvService(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<RemoteControlService>(
    () => RemoteControlService(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<ContributorsService>(
    () => ContributorsService(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<AnilistLinkStore>(AnilistLinkStore());
  getIt.registerSingleton<AnilistService>(
    AnilistService(
      backendDio: getIt<Dio>(),
      hive: getIt<HiveService>(),
      links: getIt<AnilistLinkStore>(),
    ),
  );
  getIt.registerLazySingleton<AniSkipService>(() => AniSkipService());
  getIt.registerLazySingleton<BackupService>(
    () => BackupService(folders: getIt<ListFolderStore>()),
  );

  getIt.registerLazySingleton<ProviderProbe>(
    () => ProviderProbe(
      engine: getIt<CrossSearchEngine>(),
      episodes: getIt<GetEpisodesUseCase>(),
      resolve: getIt<ResolveMediaUseCase>(),
      dio: getIt<Dio>(),
    ),
  );

  getIt.registerLazySingleton<AlternateSourceService>(
    () => AlternateSourceService(
      engine: getIt<CrossSearchEngine>(),
      providers: getIt<GetProvidersUseCase>(),
      episodes: getIt<GetEpisodesUseCase>(),
      hidden: getIt<HiveService>().getHiddenProviders,
      // A Stremio stream addon borrows Cinemeta's list, so it "has" every
      // title there is until it is asked for a stream.
      confirm: (s, at) =>
          !kStoreEdition && s.provider.id.startsWith(StremioAddon.prefix)
          ? getIt<StremioBridge>().hasStreams(
              s.provider.id,
              s.item.url,
              season: at?.season,
              episode: at?.number,
            )
          : true,
    ),
  );

  // Failed tracker writes, kept and sent again. Before both trackers, which
  // register their senders with it as they are built.
  getIt.registerSingleton<TrackerOutbox>(TrackerOutbox()..start());
  getIt.registerSingleton<AnilistTracker>(
    AnilistTracker(
      service: getIt<AnilistService>(),
      links: getIt<AnilistLinkStore>(),
      outbox: getIt<TrackerOutbox>(),
    ),
  );

  // MyAnimeList. Same account-owned shape as AniList above, with one dependency
  // that looks odd and is deliberate: the MAL tracker holds the AniList one as a
  // MATCHER. AniList search needs no token, and it publishes the MAL id for the
  // same entry, so a title matched once serves both trackers instead of being
  // matched twice — and matched twice is matched wrong twice.
  getIt.registerSingleton<MalLinkStore>(MalLinkStore());
  getIt.registerSingleton<MalService>(
    MalService(
      backendDio: getIt<Dio>(),
      hive: getIt<HiveService>(),
      links: getIt<MalLinkStore>(),
    ),
  );
  getIt.registerSingleton<MalTracker>(
    MalTracker(
      service: getIt<MalService>(),
      links: getIt<MalLinkStore>(),
      anilist: getIt<AnilistTracker>(),
      outbox: getIt<TrackerOutbox>(),
    ),
  );
  // Whatever was left waiting last time, once startup has settled: the
  // trackers' own connections are restored asynchronously, and a send before
  // then would find nobody connected and keep everything for next time.
  unawaited(
    Future<void>.delayed(
      const Duration(seconds: 10),
      () => getIt<TrackerOutbox>().flush(),
    ),
  );

  getIt.registerSingleton<AuthRemoteDataSource>(
    AuthRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<LinkTvRemoteDataSource>(
    LinkTvRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<HomeDataSource>(HomeDataSource(dio: getIt<Dio>()));
  getIt.registerSingleton<DetailDataSource>(
    DetailDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<SearchDataSource>(
    SearchDataSource(dio: getIt<Dio>()),
  );

  getIt.registerSingleton<GoogleAuthService>(GoogleAuthService());
  getIt.registerSingleton<AuthRepository>(
    AuthRepositoryImpl(getIt<AuthRemoteDataSource>(), getIt<HiveService>()),
  );
  getIt.registerSingleton<LinkTvRepository>(
    LinkTvRepositoryImpl(getIt<LinkTvRemoteDataSource>()),
  );
  getIt.registerSingleton<ProviderDataSource>(
    ProviderDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<ProviderRegistry>(
    ProviderRegistry(
      source: getIt<ProviderDataSource>(),
      external: (id) => getIt<ZangetsuRepoStore>().providerById(
        id,
        allowAdult: getIt<HiveService>().showAdultContent,
      ),
    ),
  );
  getIt.registerSingleton<ExtractorRemote>(ExtractorRemote(dio: getIt<Dio>()));
  getIt.registerSingleton<ExtractorCache>(ExtractorCache());
  getIt.registerSingleton<DartFetch>(
    DartFetch.create(
      cfService: getIt<CfBypassService>(),
      backendDio: getIt<Dio>(),
    ),
  );
  getIt.registerSingleton<StreakRemoteDataSource>(
    StreakRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<StreakService>(
    StreakService(
      remote: getIt<StreakRemoteDataSource>(),
      hive: getIt<HiveService>(),
      onAchievements: getIt<AchievementsService>().celebrate,
    ),
  );
  getIt.registerSingleton<SocialRemoteDataSource>(
    SocialRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<SocialService>(
    SocialService(
      remote: getIt<SocialRemoteDataSource>(),
      hive: getIt<HiveService>(),
    ),
  );
  getIt.registerLazySingleton<TokenRefresher>(
    () => TokenRefresher(getIt<HiveService>()),
  );
  getIt.registerSingleton<WatchPartyRemoteDataSource>(
    WatchPartyRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<WatchPartyService>(
    WatchPartyService(
      remote: getIt<WatchPartyRemoteDataSource>(),
      hive: getIt<HiveService>(),
      tokenRefresher: getIt<TokenRefresher>(),
    ),
  );
  getIt.registerLazySingleton<PendingPartyCode>(() {
    const key = 'pending_party_code';
    final box = Hive.box(AppConstants.settingsBox);
    return PendingPartyCode(
      read: () => box.get(key) as String?,
      write: (v) => v == null ? box.delete(key) : box.put(key, v),
    );
  });
  getIt.registerLazySingleton<WatchServicesDataSource>(
    () => WatchServicesDataSource(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<WatchServicesRepository>(
    () => WatchServicesRepositoryImp(getIt<WatchServicesDataSource>()),
  );
  getIt.registerLazySingleton<WatchServicesUseCase>(
    () => WatchServicesUseCase(getIt<WatchServicesRepository>()),
  );
  getIt.registerLazySingleton<LocalHlsProxy>(
    () => LocalHlsProxy(getIt<DartFetch>().dio),
  );
  getIt.registerLazySingleton<RangeRelay>(RangeRelay.new);
  getIt.registerLazySingleton<DownloadServer>(DownloadServer.new);
  getIt.registerSingleton<JsRuntimeService>(
    JsRuntimeService(
      remote: getIt<ExtractorRemote>(),
      cache: getIt<ExtractorCache>(),
      dartFetch: getIt<DartFetch>(),
      providers: getIt<ProviderRegistry>(),
    ),
  );
  // Mangayomi JS extensions. Registered unconditionally — unlike the Kotlin
  // hosts these run wherever there is a WebView, which is the whole reason they
  // exist here (iOS/macOS/Windows extension support).
  getIt.registerLazySingleton<MangayomiRepoStore>(
    () => MangayomiRepoStore(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<ZangetsuRepoStore>(
    () => ZangetsuRepoStore(dio: getIt<Dio>(), cache: getIt<ExtractorCache>()),
  );
  getIt.registerLazySingleton<MangayomiRuntime>(
    () => MangayomiRuntime(
      store: getIt<MangayomiRepoStore>(),
      dartFetch: getIt<DartFetch>(),
    ),
  );
  getIt.registerLazySingleton<MangayomiBridge>(
    () => MangayomiBridge(
      runtime: getIt<MangayomiRuntime>(),
      store: getIt<MangayomiRepoStore>(),
    ),
  );
  getIt.registerLazySingleton<JellyfinServerStore>(JellyfinServerStore.new);
  getIt.registerLazySingleton<JellyfinApi>(() {
    final api = JellyfinApi(
      deviceId: () => getIt<JellyfinServerStore>().deviceId,
    );
    PackageInfo.fromPlatform()
        .then((info) => api.clientVersion = info.version)
        .catchError((Object _) => api.clientVersion);
    return api;
  });
  getIt.registerLazySingleton<JellyfinBridge>(
    () => JellyfinBridge(
      api: getIt<JellyfinApi>(),
      store: getIt<JellyfinServerStore>(),
    ),
  );
  getIt.registerLazySingleton<JellyfinReporter>(
    () => JellyfinReporter(
      bridge: getIt<JellyfinBridge>(),
      api: getIt<JellyfinApi>(),
      store: getIt<JellyfinServerStore>(),
      suppressed: () => getIt<HiveService>().isIncognito,
    ),
  );

  if (!kStoreEdition) {
    getIt.registerLazySingleton<StremioAddonStore>(StremioAddonStore.new);
    getIt.registerLazySingleton<StremioClient>(StremioClient.new);
    getIt.registerLazySingleton<StremioBridge>(
      () => StremioBridge(
        client: getIt<StremioClient>(),
        store: getIt<StremioAddonStore>(),
        youtube: (id) async =>
            (await getIt<TrailerService>().resolve(id))?.streamUrl,
        torrents: () => TorrentEngine().isSupported,
        playsMatroska: () => PlayableContainer.playsEbml,
        adultAllowed: () => getIt<HiveService>().showAdultContent,
        onPrivateLink: PlayerLog.hide,
      ),
    );
    PlayerLog.privateParts = () => [
      for (final a in getIt<StremioAddonStore>().addons())
        ...StremioUrls.privateParts(a.manifestUrl),
    ];
  }
  getIt.registerLazySingleton<ArchiveBridge>(ArchiveBridge.new);

  // Browsing a source without becoming it: both kinds of catalogue answer
  // through one repository, so the hub renders them with one widget.
  getIt.registerLazySingleton<SourceBrowseRepository>(
    () => SourceBrowseRepository(
      dio: getIt<Dio>(),
      bridge: getIt<MangayomiBridge>(),
      jellyfin: getIt<JellyfinBridge>(),
      stremio: kStoreEdition ? null : getIt<StremioBridge>(),
      archive: getIt<ArchiveBridge>(),
    ),
  );
  getIt.registerSingleton<SourceCheckStore>(SourceCheckStore.shared);
  getIt.registerLazySingleton<SourceCheckService>(
    () => SourceCheckService(
      browse: getIt<SourceBrowseRepository>(),
      store: getIt<SourceCheckStore>(),
    ),
  );
  getIt.registerLazySingleton<ExtractorRunner>(
    () => ExtractorRunner(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<ProviderManager>(
    () => ProviderManager(
      detailDataSource: getIt<DetailDataSource>(),
      homeDataSource: getIt<HomeDataSource>(),
      searchDataSource: getIt<SearchDataSource>(),
      extractor: getIt<ExtractorRunner>(),
      hiveService: getIt<HiveService>(),
    ),
  );
  getIt.registerSingleton<HomeRepository>(
    HomeRepositoryImp(
      getIt<HomeDataSource>(),
      mangayomi: getIt<MangayomiBridge>(),
      jellyfin: getIt<JellyfinBridge>(),
      stremio: kStoreEdition ? null : getIt<StremioBridge>(),
      archive: getIt<ArchiveBridge>(),
      jsRuntime: getIt<JsRuntimeService>(),
      hive: getIt<HiveService>(),
      onOutcome: (id, ok, error) =>
          getIt<SourceCheckService>().observe(id, ok: ok, error: error),
    ),
  );
  getIt.registerLazySingleton<PickedForYouSource>(
    () => PickedForYouSource(
      load: (slug) => getIt<HomeRepository>().loadViewAll(
        key: 'catalogue-genre',
        slug: slug,
      ),
    ),
  );
  getIt.registerLazySingleton<GenreCatalog>(
    () => GenreCatalog(
      fetch: (catalogue) =>
          getIt<SearchDataSource>().getCatalogueGenres(catalogue),
    ),
  );
  getIt.registerLazySingleton<OnboardingController>(
    () => OnboardingController(
      store: HiveOnboardingStore(getIt<HiveService>()),
      isSignedIn: () => getIt<HiveService>().isLoggedIn,
      notificationsSupported: () => Platform.isAndroid && !isTvPlatform,
      notificationsGranted: () =>
          getIt<NotificationService>().permissionGranted,
      widgetsSupported: () => HomeWidgetSync.supported,
    ),
  );
  getIt.registerLazySingleton<TvPairingService>(
    () => TvPairingService(dio: getIt<Dio>(), hive: getIt<HiveService>()),
  );
  getIt.registerSingleton<SearchRepository>(
    SearchRepositoryImp(
      dataSource: getIt<SearchDataSource>(),
      mangayomi: getIt<MangayomiBridge>(),
      jellyfin: getIt<JellyfinBridge>(),
      stremio: kStoreEdition ? null : getIt<StremioBridge>(),
      archive: getIt<ArchiveBridge>(),
      jsRuntime: getIt<JsRuntimeService>(),
      hive: getIt<HiveService>(),
    ),
  );
  // Metadata autocomplete for the search field. Lazy because a user who never
  // opens Search never pays for its Dio client, and a singleton because its
  // whole value is the cache it accumulates while someone types.
  // Registered before anything that reports, and a singleton because the SDK
  // holds one queue. Started separately in main() — construction must not do
  // I/O, so a test that builds the graph does not reach the network.
  getIt.registerLazySingleton<Analytics>(
    () => Analytics(
      // Read per call, not captured: incognito is a toggle someone flips
      // mid-session and the whole point is that it takes effect then.
      suppressed: () => getIt<HiveService>().isIncognito,
    ),
  );
  getIt.registerLazySingleton<TitleSuggestionService>(
    () => TitleSuggestionService(
      anilist: AnilistApi(),
      dataSource: getIt<SearchDataSource>(),
    ),
  );
  getIt.registerLazySingleton<SourceHealthStore>(
    () => SourceHealthStore(remote: getIt<SearchDataSource>().providerHealth),
  );
  getIt.registerLazySingleton<CrossSearchEngine>(
    () => CrossSearchEngine(
      jsRuntime: getIt<JsRuntimeService>(),
      dataSource: getIt<SearchDataSource>(),
      mangayomi: getIt<MangayomiBridge>(),
      jellyfin: getIt<JellyfinBridge>(),
      stremio: kStoreEdition ? null : getIt<StremioBridge>(),
      archive: getIt<ArchiveBridge>(),
      health: getIt<SourceHealthStore>(),
    ),
  );
  getIt.registerSingleton<WebViewStreamExtractor>(WebViewStreamExtractor());
  getIt.registerSingleton<DetailRepository>(
    DetailRepositoryImpl(
      getIt<DetailDataSource>(),
      mangayomi: getIt<MangayomiBridge>(),
      jellyfin: getIt<JellyfinBridge>(),
      stremio: kStoreEdition ? null : getIt<StremioBridge>(),
      archive: getIt<ArchiveBridge>(),
      jsRuntime: getIt<JsRuntimeService>(),
      hive: getIt<HiveService>(),
    ),
  );
  getIt.registerSingleton<CommentsDataSource>(
    CommentsDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<TimedReactionsDataSource>(
    TimedReactionsDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<ShortsRemoteDataSource>(
    ShortsRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<CommentsRepository>(
    CommentsRepositoryImpl(getIt<CommentsDataSource>()),
  );
  getIt.registerSingleton<ProviderRepository>(
    ProviderRepositoryImpl(getIt<ProviderDataSource>(), getIt<HiveService>()),
  );
  getIt.registerSingleton<ShortsRepository>(
    ShortsRepositoryImpl(getIt<ShortsRemoteDataSource>()),
  );
  getIt.registerSingleton<NotificationsDataSource>(
    NotificationsDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<NotificationsRepository>(
    NotificationsRepositoryImpl(getIt<NotificationsDataSource>()),
  );
  getIt.registerSingleton<NotificationService>(
    NotificationService(repository: getIt<NotificationsRepository>()),
  );
  getIt.registerSingleton<BannersDataSource>(
    BannersDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<BannersRepository>(
    BannersRepositoryImpl(getIt<BannersDataSource>()),
  );
  // Recommended extension repos for the sources pages — backend-curated with a
  // compiled-in fallback, so the list survives an outage.
  getIt.registerLazySingleton<CatalogRepository>(
    () => CatalogRepository(dio: getIt<Dio>()),
  );
  getIt.registerLazySingleton<ExtensionRepoRepository>(
    () => ExtensionRepoRepository(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<ReportsDataSource>(
    ReportsDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<ReportsRepository>(
    ReportsRepositoryImpl(getIt<ReportsDataSource>()),
  );
  getIt.registerLazySingleton<SupportRepository>(
    () => SupportRepository(
      dio: getIt<Dio>(),
      deviceKey: () => getIt<HiveService>().supportDeviceKey,
      // Push is Android-only in this app (NotificationService.setup).
      pushToken: () async => hasFirebase
          ? await FirebaseMessaging.instance.getToken()
          : null,
    ),
  );
  getIt.registerSingleton<AppUpdaterDataSource>(
    AppUpdaterDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<AppUpdaterRepository>(
    AppUpdaterRepositoryImpl(getIt<AppUpdaterDataSource>()),
  );
  getIt.registerSingleton<UpdateChecker>(
    UpdateChecker(repository: getIt<AppUpdaterRepository>()),
  );

  getIt.registerSingleton<MyListRemoteDataSource>(
    MyListRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<MyListLocalDataSource>(MyListLocalDataSource());
  getIt.registerSingleton<PrivateListService>(PrivateListService());
  getIt.registerSingleton<ListFolderStore>(ListFolderStore());
  getIt.registerSingleton<ListFolderSync>(
    ListFolderSync(
      remote: ListFoldersRemoteDataSource(dio: getIt<Dio>()),
      store: getIt<ListFolderStore>(),
      account: () {
        final hive = getIt<HiveService>();
        return hive.isLoggedIn ? hive.getUser()?.id ?? '' : null;
      },
      reconnects: Connectivity().onConnectivityChanged.where(
        (r) => r.any((c) => c != ConnectivityResult.none),
      ),
    ),
  );
  getIt.registerSingleton<MyListRepository>(
    MyListRepositoryImpl(
      getIt<MyListRemoteDataSource>(),
      getIt<MyListLocalDataSource>(),
      getIt<HiveService>(),
      folders: getIt<ListFolderSync>(),
      reconnects: Connectivity().onConnectivityChanged.where(
        (r) => r.any((c) => c != ConnectivityResult.none),
      ),
    ),
  );
  // User-curated lists (Watch Later / Watched). One repository serves both —
  // the kind is a parameter, mirroring the server's single handler.
  getIt.registerSingleton<UserListsRemoteDataSource>(
    UserListsRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<UserListsRepository>(
    UserListsRepositoryImpl(
      getIt<UserListsRemoteDataSource>(),
      getIt<HiveService>(),
      reconnects: Connectivity().onConnectivityChanged.where(
        (r) => r.any((c) => c != ConnectivityResult.none),
      ),
    ),
  );

  getIt.registerSingleton<GetFavoritesUseCase>(
    GetFavoritesUseCase(getIt<MyListRepository>()),
  );
  getIt.registerSingleton<AddFavoriteUseCase>(
    AddFavoriteUseCase(getIt<MyListRepository>()),
  );
  getIt.registerSingleton<RemoveFavoriteUseCase>(
    RemoveFavoriteUseCase(getIt<MyListRepository>()),
  );
  getIt.registerSingleton<SyncFavoritesUseCase>(
    SyncFavoritesUseCase(getIt<MyListRepository>()),
  );
  getIt.registerSingleton<GetShortsUseCase>(
    GetShortsUseCase(getIt<ShortsRepository>()),
  );
  getIt.registerSingleton<GetShortUseCase>(
    GetShortUseCase(getIt<ShortsRepository>()),
  );
  getIt.registerSingleton<IncreaseShortViewUseCase>(
    IncreaseShortViewUseCase(getIt<ShortsRepository>()),
  );
  getIt.registerSingleton<ToggleShortLikeUseCase>(
    ToggleShortLikeUseCase(getIt<ShortsRepository>()),
  );

  getIt.registerLazySingleton<RecapRemoteDataSource>(
    () => RecapRemoteDataSource(dio: getIt<Dio>()),
  );

  // ---- Buff (trivia) ----
  getIt.registerSingleton<TriviaRemoteDataSource>(
    TriviaRemoteDataSource(dio: getIt<Dio>()),
  );
  getIt.registerSingleton<TriviaRepository>(
    TriviaRepositoryImpl(getIt<TriviaRemoteDataSource>()),
  );
  getIt.registerSingleton<CreateRoundUseCase>(
    CreateRoundUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<StartClipUseCase>(
    StartClipUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<SubmitAnswerUseCase>(
    SubmitAnswerUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<CompleteRoundUseCase>(
    CompleteRoundUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<ResumeRoundUseCase>(
    ResumeRoundUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<SearchCastUseCase>(
    SearchCastUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<GetPopularCastUseCase>(
    GetPopularCastUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<GetActorProfileUseCase>(
    GetActorProfileUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<GetLeaderboardUseCase>(
    GetLeaderboardUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<GetTopFansUseCase>(
    GetTopFansUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<CreateChallengeUseCase>(
    CreateChallengeUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<GetChallengeUseCase>(
    GetChallengeUseCase(getIt<TriviaRepository>()),
  );
  getIt.registerSingleton<JoinChallengeUseCase>(
    JoinChallengeUseCase(getIt<TriviaRepository>()),
  );

  getIt.registerSingleton<GetDetailUseCase>(
    GetDetailUseCase(getIt<DetailRepository>()),
  );
  getIt.registerSingleton<GetEpisodesUseCase>(
    GetEpisodesUseCase(getIt<DetailRepository>()),
  );
  getIt.registerSingleton<FollowService>(
    FollowService(
      hive: getIt<HiveService>(),
      getEpisodes: getIt<GetEpisodesUseCase>(),
      notifications: getIt<NotificationService>(),
    ),
  );
  getIt.registerSingleton<ReleaseFeedStore>(ReleaseFeedStore());
  getIt.registerSingleton<FollowSyncService>(
    FollowSyncService(
      remote: FollowSyncRemoteDataSource(dio: getIt<Dio>()),
      follows: getIt<FollowService>(),
      isSignedIn: () => getIt<HiveService>().isLoggedIn,
    ),
  );
  getIt<FollowService>().sink = getIt<FollowSyncService>();
  getIt.registerSingleton<TraktLinkStore>(TraktLinkStore());
  getIt.registerSingleton<TraktService>(
    TraktService(backendDio: getIt<Dio>(), links: getIt<TraktLinkStore>()),
  );
  getIt.registerSingleton<TraktTracker>(
    TraktTracker(
      service: getIt<TraktService>(),
      outbox: getIt<TrackerOutbox>(),
    ),
  );
  getIt.registerSingleton<WatchedEpisodes>(
    WatchedEpisodes(
      history: getIt<HistoryService>(),
      report: (run, episodes) => reportMarkedEpisodes(
        run,
        episodes,
        incognito: getIt<HiveService>().isIncognito,
        anilist: getIt<AnilistTracker>(),
        mal: getIt<MalTracker>(),
        trakt: getIt<TraktTracker>(),
      ),
    ),
  );
  getIt.registerSingleton<ResolveMediaUseCase>(
    ResolveMediaUseCase(getIt<DetailRepository>()),
  );
  getIt.registerSingleton<GetPagesUseCase>(
    GetPagesUseCase(getIt<DetailRepository>()),
  );
  // One probe for both questions: is a mirror playable media, and does a
  // direct file turn out to be a web page (refused at tap time, not minutes
  // later in the list).
  final downloadProbe = DownloadMediaProbe(getIt<DartFetch>().dio);
  getIt.registerSingleton<DownloadRequestBuilder>(
    DownloadRequestBuilder(
      resolve: getIt<ResolveMediaUseCase>(),
      getPages: getIt<GetPagesUseCase>(),
      canDownload: downloadProbe.accepts,
      servesWebPage: downloadProbe.servesWebPage,
      resolveEmbed: (media) async {
        final stream = await getIt<WebViewStreamExtractor>().extract(
          pageUrl: media.videoUrl,
          pageHeaders: media.headers,
          config:
              media.extractor ??
              ExtractorConfigEntity(
                hostPattern: Uri.tryParse(media.videoUrl)?.host ?? '',
                urlPatterns: const ['.m3u8', '.mpd', '.mp4'],
                captureHeaders: const [
                  'Referer',
                  'Origin',
                  'User-Agent',
                  'Cookie',
                ],
              ),
        );
        if (stream == null) return null;
        return MediaResolveEntity(
          videoUrl: stream.url,
          headers: stream.headers,
          type: stream.playType,
          subtitles: media.subtitles,
        );
      },
    ),
  );
  getIt.registerSingleton<DownloadBatchQueue>(
    DownloadBatchQueue(
      builder: getIt<DownloadRequestBuilder>(),
      enqueue: getIt<EnqueueDownloadUseCase>(),
      downloads: getIt<GetDownloadsUseCase>(),
    ),
  );
  getIt.registerSingleton<AutomationSettings>(AutomationSettings());
  getIt.registerSingleton<TitleSynopsis>(TitleSynopsis(getIt<Dio>()));
  getIt.registerSingleton<TitleRelations>(
    TitleRelations(
      anilist: () => getIt<AnilistService>().api,
      links: () => getIt<AnilistLinkStore>(),
      tmdb: () => TmdbRelations(getIt<Dio>()),
    ),
  );
  getIt.registerSingleton<PreparedStream>(
    PreparedStream(
      resolve: getIt<ResolveMediaUseCase>(),
      enabled: () => getIt<AutomationSettings>().prefetchNextEpisode,
      unmetered: AutoDownloadService.onUnmeteredNetwork,
    ),
  );
  getIt.registerSingleton<AutoDownloadService>(
    AutoDownloadService(
      settings: getIt<AutomationSettings>(),
      downloads: getIt<DownloadRepository>(),
      builder: getIt<DownloadRequestBuilder>(),
      isReader: (provider) => provider.opensReader,
      isWatched: (item) => isDownloadWatched(
        item,
        history: getIt<HistoryService>(),
        chapters: ChapterReadStore(),
      ),
      notify: (queued) => getIt<NotificationService>().showLocalNotification(
        id: 0x5a0d,
        title: 'automation.notify_title'.tr(),
        body: 'automation.notify_body'.plural(queued),
        data: const {'type': 'auto_download'},
      ),
    )..start(),
  );
  getIt.registerSingleton<ReleaseWatch>(
    ReleaseWatch(
      follows: getIt<FollowService>(),
      sync: getIt<FollowSyncService>(),
      feed: getIt<ReleaseFeedStore>(),
      notifications: getIt<NotificationService>(),
      isSignedIn: () => getIt<HiveService>().isLoggedIn,
      intervalHours: () => getIt<LibraryUpdateScheduler>().intervalHours,
      adult: () => getIt<HiveService>().showAdultContent,
      pushReaches: NotificationService.pushReaches,
      namespaceOf: (id) => getIt<ProfileSession>().byId(id)?.namespace,
    ),
  );
  getIt.registerSingleton<LibraryUpdateScheduler>(
    LibraryUpdateScheduler(
      follow: getIt<FollowService>(),
      autoDownload: getIt<AutoDownloadService>(),
      runCheck: (auto) =>
          getIt<ReleaseWatch>().checkNow(onChecked: auto?.collect),
    )..start(),
  );
  getIt<ReleaseWatch>().start();
  // Android home screen widgets. Started after the first frame (see app.dart):
  // the snapshot is written in the viewer's language, which is only known
  // once the translations have loaded.
  getIt.registerSingleton<HomeWidgetSync>(
    HomeWidgetSync(
      history: getIt<HistoryService>(),
      streak: getIt<StreakService>(),
      hive: getIt<HiveService>(),
      anilist: getIt<AnilistService>(),
      profiles: getIt<ProfileSession>(),
      openable: _installedSources,
      // The server's, once known; the catalogue's until then.
      streakTiers: () {
        if (getIt.isRegistered<AchievementsService>()) {
          final view = getIt<AchievementsService>().state.value;
          for (final f in view?.families ?? const <AchievementFamily>[]) {
            if (f.id == 'streak' && f.tiers.isNotEmpty) return f.tiers;
          }
        }
        return const [7, 30, 100, 365];
      },
    ),
  );
  getIt.registerSingleton<ViewAllUseCase>(
    ViewAllUseCase(getIt<HomeRepository>()),
  );
  getIt.registerSingleton<LoginUseCase>(LoginUseCase(getIt<AuthRepository>()));
  getIt.registerSingleton<GoogleLoginUseCase>(
    GoogleLoginUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<RegisterUseCase>(
    RegisterUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<VerifyOtpUseCase>(
    VerifyOtpUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<RequestPasswordResetUseCase>(
    RequestPasswordResetUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<ResetPasswordUseCase>(
    ResetPasswordUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<ResendOtpUseCase>(
    ResendOtpUseCase(getIt<AuthRepository>()),
  );
  getIt.registerSingleton<HomeUseCase>(HomeUseCase(getIt<HomeRepository>()));
  getIt.registerLazySingleton<TonightPool>(
    () => TonightPool(
      hive: getIt<HiveService>(),
      history: getIt<HistoryService>(),
      myList: getIt<MyListLocalDataSource>(),
      privateList: getIt<PrivateListService>(),
      lists: getIt<UserListsRepository>(),
      downloads: getIt<GetDownloadsUseCase>(),
      offlineTitles: getIt<OfflineTitleRepository>(),
      providers: getIt<ProviderManager>(),
      catalogues: getIt<CatalogueResolver>(),
      health: getIt<SourceHealthStore>(),
      viewAll: getIt<ViewAllUseCase>(),
      detail: getIt<GetDetailUseCase>(),
      store: TonightStore(),
      hasNoNetwork: _hasNoNetwork,
    ),
  );
  getIt.registerSingleton<SearchUseCase>(
    SearchUseCase(repository: getIt<SearchRepository>()),
  );
  getIt.registerSingleton<GenreUseCase>(
    GenreUseCase(repository: getIt<SearchRepository>()),
  );
  getIt.registerSingleton<GetProvidersUseCase>(
    GetProvidersUseCase(getIt<ProviderRepository>()),
  );

  getIt.registerLazySingleton<AuthBloc>(
    () => AuthBloc(
      loginUseCase: getIt<LoginUseCase>(),
      googleLoginUseCase: getIt<GoogleLoginUseCase>(),
      googleAuthService: getIt<GoogleAuthService>(),
      registerUseCase: getIt<RegisterUseCase>(),
      verifyOtpUseCase: getIt<VerifyOtpUseCase>(),
      resendOtpUseCase: getIt<ResendOtpUseCase>(),
      requestPasswordResetUseCase: getIt<RequestPasswordResetUseCase>(),
      resetPasswordUseCase: getIt<ResetPasswordUseCase>(),
      authRepository: getIt<AuthRepository>(),
      hiveService: getIt<HiveService>(),
      notificationService: getIt<NotificationService>(),
      syncFavorites: getIt<SyncFavoritesUseCase>(),
    ),
  );
  getIt.registerFactory(
    () => NotificationsBloc(repository: getIt<NotificationsRepository>()),
  );
  getIt.registerFactory(
    () => BannersBloc(repository: getIt<BannersRepository>()),
  );
  getIt.registerLazySingleton<CatalogueResolver>(
    () => CatalogueResolver.using(
      getIt<AlternateSourceService>(),
      getIt<HiveService>(),
      getIt<GetProvidersUseCase>(),
      getIt<ProviderManager>(),
    ),
  );
  getIt.registerLazySingleton(RecordMemo<AnilistMediaDetail>.new);
  getIt.registerLazySingleton(
    () => SavedTitleMover(
      myList: getIt<MyListRepository>(),
      private: getIt<PrivateListService>(),
      follows: getIt<FollowService>(),
      lists: getIt<UserListsRepository>(),
      serverWatches: (title) => getIt<ReleaseWatch>().serverWatches(title),
    ),
  );
  getIt.registerLazySingleton(
    () => PrivateMover(
      private: getIt<PrivateListService>(),
      addFavorite: getIt<AddFavoriteUseCase>(),
      removeFavorite: getIt<RemoveFavoriteUseCase>(),
      history: getIt<HistoryService>(),
      follows: getIt<FollowService>(),
      lists: getIt<UserListsRepository>(),
    ),
  );
  getIt.registerFactory(
    () => DetailBloc(
      useCase: getIt<GetDetailUseCase>(),
      resolver: getIt<CatalogueResolver>(),
      anilist: getIt<AnilistService>().api,
      records: getIt<RecordMemo<AnilistMediaDetail>>(),
      tmdbDetail: (url) =>
          getIt<DetailDataSource>().getCatalogueDetail('tmdb', url),
      offline: getIt<OfflineTitleRepository>(),
      isOffline: _hasNoNetwork,
    ),
  );
  getIt.registerFactory(
    () => FavoriteBloc(
      addFavorite: getIt<AddFavoriteUseCase>(),
      removeFavorite: getIt<RemoveFavoriteUseCase>(),
      local: getIt<MyListLocalDataSource>(),
    ),
  );
  getIt.registerFactory(
    () => EpisodesBloc(
      useCase: getIt<GetEpisodesUseCase>(),
      offline: getIt<OfflineTitleRepository>(),
      isOffline: _hasNoNetwork,
    ),
  );
  getIt.registerFactory(() => ViewAllBloc(useCase: getIt<ViewAllUseCase>()));
  // A singleton, unlike every other bloc here, and deliberately: HomeContent is
  // torn down and rebuilt on every HomeLoading -> HomeLoaded, so a per-screen
  // instance would refetch a country's services on every source switch and
  // every pull-to-refresh. What it holds is a fact about a country, not about
  // the current source.
  getIt.registerLazySingleton(
    () => WatchServicesBloc(useCase: getIt<WatchServicesUseCase>()),
  );
  getIt.registerFactory(
    () => HomeBloc(
      useCase: getIt<HomeUseCase>(),
      currentProvider: () => getIt<HiveService>().getCurrentProvider(),
    ),
  );
  getIt.registerFactory(
    () => SearchBloc(
      searchUseCase: getIt<SearchUseCase>(),
      genreUseCase: getIt<GenreUseCase>(),
      suggestions: getIt<TitleSuggestionService>(),
    ),
  );
  getIt.registerFactory(
    () => ShortsBloc(
      getShorts: getIt<GetShortsUseCase>(),
      increaseView: getIt<IncreaseShortViewUseCase>(),
      toggleLike: getIt<ToggleShortLikeUseCase>(),
      hiveService: getIt<HiveService>(),
    ),
  );
  getIt.registerFactory(
    () => TriviaHubBloc(getLeaderboard: getIt<GetLeaderboardUseCase>()),
  );
  getIt.registerFactory(
    () => CastBloc(
      searchCast: getIt<SearchCastUseCase>(),
      getPopularCast: getIt<GetPopularCastUseCase>(),
    ),
  );
  getIt.registerFactory(
    () => GameBloc(
      createRound: getIt<CreateRoundUseCase>(),
      startClip: getIt<StartClipUseCase>(),
      submitAnswer: getIt<SubmitAnswerUseCase>(),
      completeRound: getIt<CompleteRoundUseCase>(),
    ),
  );
  getIt.registerFactory(
    () => LeaderboardBloc(getLeaderboard: getIt<GetLeaderboardUseCase>()),
  );
  getIt.registerFactory(
    () => TopFansBloc(getTopFans: getIt<GetTopFansUseCase>()),
  );
  getIt.registerFactory(
    () => ChallengeBloc(
      getChallenge: getIt<GetChallengeUseCase>(),
      joinChallenge: getIt<JoinChallengeUseCase>(),
    ),
  );
  getIt.registerFactory(
    () => ProviderBloc(
      useCase: getIt<GetProvidersUseCase>(),
      hiveService: getIt<HiveService>(),
      providerManager: getIt<ProviderManager>(),
      providerRegistry: getIt<ProviderRegistry>(),
    ),
  );
  getIt.registerFactory(
    () => CommentsBloc(
      repository: getIt<CommentsRepository>(),
      hiveService: getIt<HiveService>(),
    ),
  );

  getIt.registerSingleton<AppLockLocalDataSource>(
    AppLockLocalDataSource(
      hiveService: getIt<HiveService>(),
      biometrics: getIt<DeviceBiometrics>(),
    ),
  );
  getIt.registerSingleton<AppLockRepository>(
    AppLockRepositoryImpl(
      getIt<AppLockLocalDataSource>(),
      wipeProtected: () async {
        await getIt<PrivateListService>().clearAll();
        await ProfileStorage.clearPrivateLists();
      },
    ),
  );
  getIt.registerSingleton<AppLockGate>(AppLockGate(getIt<AppLockRepository>()));

  getIt.registerLazySingleton<NavController>(() => NavController());

  // One engine for the app: the platform synthesizer is a single shared
  // service, and a second plugin instance would talk over the first.
  getIt.registerLazySingleton<TtsEngine>(() => FlutterTtsEngine());
}

/// Everything that caches what the active profile's boxes held, told that
/// they now hold someone else's; then the new profile's server data pulled.
Future<void> _onProfileScopeChanged({required bool resync}) async {
  getIt<HistoryService>().revision.value++;
  getIt<MomentsService>().revision.value++;
  getIt<MyListLocalDataSource>().revision.value++;
  getIt<ListFolderStore>().revision.value++;
  final private = getIt<PrivateListService>()..lock();
  private.revision.value++;
  final hive = getIt<HiveService>();
  hive.adultContentChanged.value = !hive.adultContentChanged.value;
  hive.incognitoChanged.value = hive.isIncognito;
  hive.homeRailsChanged.value = !hive.homeRailsChanged.value;
  getIt<FollowService>().revision.value++;
  getIt<ReleaseWatch>().onProfileChanged();
  getIt<AchievementsService>().reload();
  getIt<ProgressService>().reload();
  if (!resync || !hive.isLoggedIn) return;
  // Push goes to whichever profile registered last, so every switch
  // re-registers under the new X-Sozo-Profile.
  unawaited(getIt<NotificationService>().refreshRegistration());
  unawaited(getIt<FollowSyncService>().fullSync(force: true));
  unawaited(() async {
    final sync = getIt<HistorySyncService>();
    final userId = hive.getUser()?.id;
    if (userId != null && userId.isNotEmpty) await sync.adoptFor(userId);
    await sync.sync();
    await getIt<SyncFavoritesUseCase>()();
  }());
}

Future<bool> _hasNoNetwork() async {
  try {
    return isOffline(await Connectivity().checkConnectivity());
  } catch (_) {
    return false;
  }
}
