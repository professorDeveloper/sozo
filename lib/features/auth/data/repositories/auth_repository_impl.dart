import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:soplay/features/trakt/data/trakt_link_store.dart';
import 'package:soplay/features/trakt/data/trakt_service.dart';
import 'package:soplay/core/error/request_error_text.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/player/player_dock.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/features/moments/data/moments_service.dart';
import 'package:soplay/features/my_list/data/datasources/list_folder_store.dart';
import 'package:soplay/features/my_list/data/datasources/my_list_local_data_source.dart';
import 'package:soplay/features/progress/data/progress_service.dart';
import 'package:soplay/features/progress/data/watch_time_uploader.dart';
import 'package:soplay/features/stats/data/watch_stats_store.dart';
import 'package:soplay/features/streak/data/streak_service.dart';
import 'package:soplay/features/auth/data/models/user_model.dart';
import 'package:soplay/features/auth/domain/entities/auth_token.dart';
import 'package:soplay/features/auth/domain/entities/user_entity.dart';
import '../../domain/repositories/auth_repository.dart';
import '../datasources/auth_remote_data_source.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/di/injection.dart';
import 'package:soplay/features/history/data/history_sync_service.dart';
import 'package:soplay/features/profiles/data/profile_session.dart';
import 'package:soplay/features/anilist/data/airing_reminders.dart';
import 'package:soplay/features/anilist/data/anilist_link_store.dart';
import 'package:soplay/features/anilist/data/anilist_service.dart';
import 'package:soplay/features/mal/data/mal_link_store.dart';
import 'package:soplay/features/mal/data/mal_service.dart';

class AuthRepositoryImpl implements AuthRepository {
  final AuthRemoteDataSource _remoteDataSource;
  final HiveService _hiveService;

  AuthRepositoryImpl(this._remoteDataSource, this._hiveService);

  @override
  Future<Result<AuthToken>> login(String identifier, String password) async {
    try {
      final model = await _remoteDataSource.login(identifier, password);
      if (model.accessToken.isEmpty) {
        return Failure(Exception('errors.server'.tr()));
      }
      await _hiveService.saveAuth(
        accessToken: model.accessToken,
        refreshToken: model.refreshToken,
        user: model.user as UserModel,
      );
      return Success(model);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(
            e,
            byStatus: const {
              400: 'errors.check_input',
              401: 'auth.error_credentials',
            },
          ),
        ),
      );
    }
  }

  @override
  Future<Result<AuthToken>> loginWithGoogle(String idToken) async {
    try {
      final model = await _remoteDataSource.loginWithGoogle(idToken);
      if (model.accessToken.isEmpty) {
        return Failure(Exception('errors.server'.tr()));
      }
      await _hiveService.saveAuth(
        accessToken: model.accessToken,
        refreshToken: model.refreshToken,
        user: model.user as UserModel,
      );
      return Success(model);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(
            e,
            byStatus: const {
              400: 'auth.google_failed',
              401: 'auth.google_failed',
            },
          ),
        ),
      );
    }
  }

  @override
  Future<Result<void>> requestRegisterOtp({
    required String email,
    required String username,
    required String password,
  }) async {
    try {
      await _remoteDataSource.requestRegisterOtp(
        email: email,
        username: username,
        password: password,
      );
      return const Success(null);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(
            e,
            byStatus: {400: 'errors.check_input', 409: _takenKey(e)},
          ),
        ),
      );
    }
  }

  @override
  Future<Result<void>> resendRegisterOtp(String email) async {
    try {
      await _remoteDataSource.resendRegisterOtp(email);
      return const Success(null);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(e, byStatus: const {404: 'auth.error_signup_gone'}),
        ),
      );
    }
  }

  @override
  Future<Result<AuthToken>> verifyRegisterOtp({
    required String email,
    required String code,
  }) async {
    try {
      final model = await _remoteDataSource.verifyRegisterOtp(
        email: email,
        code: code,
      );
      if (model.accessToken.isEmpty) {
        return Failure(Exception('errors.server'.tr()));
      }
      await _hiveService.saveAuth(
        accessToken: model.accessToken,
        refreshToken: model.refreshToken,
        user: model.user as UserModel,
      );
      return Success(model);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(e, byStatus: {..._codeErrors, 409: _takenKey(e)}),
        ),
      );
    }
  }

  @override
  Future<Result<void>> requestPasswordReset(String email) async {
    try {
      await _remoteDataSource.requestPasswordReset(email);
      return const Success(null);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(e, byStatus: const {400: 'auth.invalid_email'}),
        ),
      );
    }
  }

  @override
  Future<Result<AuthToken>> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    try {
      final model = await _remoteDataSource.resetPassword(
        email: email,
        code: code,
        newPassword: newPassword,
      );
      if (model.accessToken.isEmpty) {
        return Failure(Exception('errors.server'.tr()));
      }
      // Stored exactly like a verified registration: the reset issues a real
      // session, and not saving it would leave the user staring at a login
      // screen straight after proving who they are.
      await _hiveService.saveAuth(
        accessToken: model.accessToken,
        refreshToken: model.refreshToken,
        user: model.user as UserModel,
      );
      return Success(model);
    } catch (e) {
      return Failure(Exception(requestErrorText(e, byStatus: _codeErrors)));
    }
  }

  @override
  Future<Result<UserEntity>> getProfile() async {
    try {
      final user = await _remoteDataSource.getProfile();
      await _hiveService.saveUser(user);
      return Success(user);
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<Result<UserEntity>> updateProfile({
    String? username,
    String? displayName,
    String? photoUrl,
  }) async {
    try {
      final user = await _remoteDataSource.updateProfile(
        username: username,
        displayName: displayName,
        photoUrl: photoUrl,
      );
      // Cached straight away: the profile screen reads the stored user, and
      // leaving the old copy there would show the previous name until the next
      // sign-in.
      await _hiveService.saveUser(user);
      return Success(user);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(
            e,
            byStatus: const {
              400: 'errors.check_input',
              409: 'auth.error_username_taken',
            },
          ),
        ),
      );
    }
  }

  @override
  Future<Result<String>> uploadAvatar(File file) async {
    try {
      final contentType = _contentTypeFor(file.path);
      if (contentType == null) {
        return Failure(Exception('auth.avatar_bad_format'.tr()));
      }
      final slot = await _remoteDataSource.avatarUploadUrl(contentType);

      // A bare client on purpose: the presigned url already carries its own
      // authorisation, and this app's bearer token has no business reaching
      // Cloudflare.
      await Dio().put<void>(
        slot.uploadUrl,
        data: file.openRead(),
        options: Options(
          headers: {
            Headers.contentTypeHeader: contentType,
            Headers.contentLengthHeader: await file.length(),
          },
        ),
      );
      return Success(slot.publicUrl);
    } catch (e) {
      return Failure(
        Exception(
          requestErrorText(e, byStatus: const {400: 'auth.avatar_bad_format'}),
        ),
      );
    }
  }

  static String? _contentTypeFor(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => null,
    };
  }

  @override
  Future<Result<void>> deleteAccount({String? password}) async {
    try {
      await _remoteDataSource.deleteAccount(password: password);
      return const Success<void>(null);
    } on DioException catch (e) {
      final data = e.response?.data;
      return switch (data is Map ? data['code'] : null) {
        'PASSWORD_REQUIRED' => const Failure(PasswordNeeded(wrong: false)),
        'WRONG_PASSWORD' => const Failure(PasswordNeeded(wrong: true)),
        _ => Failure(Exception(requestErrorText(e))),
      };
    } catch (e) {
      return Failure(Exception(requestErrorText(e)));
    }
  }

  @override
  Future<void> logout() async {
    // The server call is a courtesy — it revokes the refresh token there. The
    // local wipe is the part that matters on this device, so it runs whatever
    // the call does, and does not wait long for it.
    try {
      await _remoteDataSource
          .logout(refreshToken: _hiveService.getRefreshToken())
          .timeout(const Duration(seconds: 6));
    } catch (_) {
    } finally {
      await _clearAccountScopedData();
    }
  }

  @override
  Future<void> clearLocalSession() => _clearAccountScopedData();

  /// Tokens are not the only account-scoped state on the device.
  ///
  /// The watch-history sync cursor points at one account's rows; left behind,
  /// the next sign-in resumes from a stranger's position and uploads this
  /// person's viewing into their history.
  ///
  /// A tracker link is account-scoped for the same reason, and worse: its token
  /// writes to a real third-party list, so a leftover one would file the next
  /// person's viewing under a stranger's AniList or MyAnimeList profile.
  Future<void> _clearAccountScopedData() async {
    // Before anything is wiped: the corner player saves its history as it
    // closes, and once the rows below are gone that save would write the
    // account's title back as nobody's, for the next account to adopt.
    await PlayerDock.instance.close();
    await _hiveService.clearAuth();
    // First, so everything below clears the default profile's boxes, which
    // are the ones that stay on the device.
    if (getIt.isRegistered<ProfileSession>()) {
      await getIt<ProfileSession>().forgetAll();
    }
    if (getIt.isRegistered<HistorySyncService>()) {
      // The rows as well as the cursor. Clearing only the cursor left the
      // previous account's watch history on screen after they signed out —
      // Continue Watching, the History page and the counts in Profile all
      // still listed it, which is the account's data outliving the account.
      await getIt<HistorySyncService>().forgetAfterSignOut();
    }
    if (getIt.isRegistered<AnilistService>()) {
      await getIt<AnilistService>().forgetLocal();
    }
    if (getIt.isRegistered<AnilistLinkStore>()) {
      await getIt<AnilistLinkStore>().clear();
    }
    if (getIt.isRegistered<MalService>()) {
      await getIt<MalService>().forgetLocal();
      await getIt<TraktService>().forgetLocal();
    }
    if (getIt.isRegistered<MalLinkStore>()) {
      await getIt<MalLinkStore>().clear();
    }
    if (getIt.isRegistered<TraktLinkStore>()) {
      await getIt<TraktLinkStore>().clear();
    }

    // Everything else the account put on this device.
    //
    // All of it is server-backed and comes back on the next sign-in: My List is
    // re-upserted from the server, the streak is refetched, and the statistics
    // are rebuilt from the account's own history. Leaving any of it behind
    // means somebody signs out, hands over the phone, and the next person opens
    // the app to another person's saved titles, streak and viewing totals.
    if (getIt.isRegistered<MyListLocalDataSource>()) {
      await getIt<MyListLocalDataSource>().clearLocalOnly();
    }
    if (getIt.isRegistered<ListFolderStore>()) {
      await getIt<ListFolderStore>().clearLocalOnly();
    }
    // Watch Later / Watched: the same kind of server-backed cache as My List,
    // and it was the one left behind.
    if (Hive.isBoxOpen(AppConstants.userListsBox)) {
      await Hive.box(AppConstants.userListsBox).clear();
    }
    if (getIt.isRegistered<StreakService>()) {
      getIt<StreakService>().reset();
    }
    if (getIt.isRegistered<ProgressService>()) {
      await getIt<ProgressService>().reset();
    }
    if (getIt.isRegistered<WatchTimeUploader>()) {
      await getIt<WatchTimeUploader>().reset();
    }
    // Not server-backed, and cleared for exactly that reason: nothing would
    // ever remove it otherwise, and a watch-time total is as personal as the
    // history it was counted from.
    await WatchStatsStore().clear();
    if (getIt.isRegistered<MomentsService>()) {
      await getIt<MomentsService>().clear();
    }
    if (getIt.isRegistered<ProfileSession>()) {
      await getIt<ProfileSession>().forgetDefault();
    }
    if (getIt.isRegistered<AiringReminders>()) {
      // Laid down from the AniList list of the person who left.
      unawaited(getIt<AiringReminders>().sync(const []));
    }
  }

  static const _codeErrors = {
    400: 'auth.error_code',
    429: 'auth.error_code_tries',
  };

  /// Which of the two is taken: the server says so only in its sentence.
  static String _takenKey(Object error) {
    final data = error is DioException ? error.response?.data : null;
    final said = data is Map ? '${data['message']}'.toLowerCase() : '';
    return said.contains('username')
        ? 'auth.error_username_taken'
        : 'auth.error_email_taken';
  }
}
