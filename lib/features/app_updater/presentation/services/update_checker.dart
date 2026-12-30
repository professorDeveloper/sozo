import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:soplay/core/constants/app_constants.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/error/result.dart';
import 'package:soplay/core/network/external_dio.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/app_updater/domain/entities/app_version_check.dart';
import 'package:soplay/features/app_updater/domain/repositories/app_updater_repository.dart';
import 'package:soplay/features/app_updater/presentation/pages/force_update_page.dart';
import 'package:soplay/features/app_updater/presentation/widgets/install_progress_dialog.dart';
import 'package:soplay/features/app_updater/presentation/widgets/update_dialog.dart';
import 'package:url_launcher/url_launcher.dart';

/// The green the updater's own surfaces share with the force-update page.
const Color _accent = Color(0xFF10B981);

class UpdateChecker {
  static const MethodChannel _platform = MethodChannel('soplay/platform');
  static const _snoozeKey = 'app_update_snoozed_until';
  static const _snoozeDuration = Duration(hours: 24);

  final AppUpdaterRepository repository;
  bool _running = false;

  UpdateChecker({required this.repository});

  /// Whether it showed anything.
  Future<bool> run(BuildContext context) =>
      kStoreEdition ? Future.value(false) : _run(context);

  Future<bool> _run(BuildContext context) async {
    if (_running) return false;
    _running = true;
    try {
      final info = await PackageInfo.fromPlatform();
      final current = int.tryParse(info.buildNumber) ?? 0;
      final platform = Platform.isIOS ? 'ios' : 'android';
      final result = await repository.check(
        platform: platform,
        currentVersion: current,
      );
      if (result is! Success<AppVersionCheck>) return false;
      final check = result.value;
      if (!check.updateAvailable) return false;
      if (!context.mounted) return false;

      if (check.forceUpdate) {
        if (!context.mounted) return false;
        await _showForceUpdate(context, check);
        return true;
      }
      if (_isSnoozed()) return false;
      if (!context.mounted) return false;
      final accepted = await showUpdateDialog(context, check);
      if (accepted == true) {
        if (!context.mounted) return true;
        await _performUpdate(context, check);
      } else {
        await _snooze();
      }
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('[UpdateChecker] $e');
      return false;
    } finally {
      _running = false;
    }
  }

  Future<void> _showForceUpdate(
    BuildContext context,
    AppVersionCheck check,
  ) async {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ForceUpdatePage(
          check: check,
          onUpdate: (ctx) => _performUpdate(ctx, check),
        ),
      ),
    );
  }

  Future<void> _performUpdate(
    BuildContext context,
    AppVersionCheck check,
  ) async {
    if (Platform.isAndroid) {
      if (check.downloadUrl != null) {
        await _downloadAndInstallApk(context, check.downloadUrl!);
      } else if (check.storeUrl != null) {
        await _openExternal(check.storeUrl!);
      }
      return;
    }
    if (check.storeUrl != null) {
      await _openExternal(check.storeUrl!);
    }
  }

  Future<void> _downloadAndInstallApk(BuildContext context, String url) async {
    final controller = InstallProgressController();
    showInstallProgressDialog(context, controller);
    // Every dialog after this point is pushed through the navigator captured
    // now: the download takes as long as it takes, and the page `context`
    // belongs to can be gone by the end of it, while the root navigator either
    // is still mounted or says so.
    final navigator = Navigator.of(context, rootNavigator: true);
    // The url comes from the backend's app-version record. Over plain http a
    // network in the middle could swap the apk, and the installer would then be
    // asked to install whatever arrived — so anything but https is refused.
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      // No browser hand-off is offered here: the link itself is the problem.
      await _failInstall(navigator, controller, 'update.install_insecure'.tr());
      return;
    }
    String? path;
    try {
      final dir = await getTemporaryDirectory();
      final filename = 'sozo-${DateTime.now().millisecondsSinceEpoch}.apk';
      path = '${dir.path}/$filename';
      await ExternalDio.instance.download(
        uri.toString(),
        path,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            controller.update(received / total);
          }
        },
      );
      // Android itself refuses an update signed with a different key, but an
      // apk with some other package name would install as a separate app. Only
      // hand the installer a file that really is this app.
      final info = await PackageInfo.fromPlatform();
      final apkPackage = await _platform.invokeMethod<String>(
        'apkPackageName',
        {'path': path},
      );
      if (apkPackage == null || apkPackage != info.packageName) {
        await _deleteQuietly(path);
        await _failInstall(
          navigator,
          controller,
          'update.install_not_sozo'.tr(),
        );
        return;
      }
      final opened = await OpenFilex.open(
        path,
        type: 'application/vnd.android.package-archive',
      );
      // Handing the apk to the installer is the one step this code cannot do
      // itself: it fails whenever "install unknown apps" is off for Sozo or no
      // package installer answers the intent, and OpenFilex reports that only
      // in its result. Unchecked, the download looked finished while nothing
      // had happened at all — and on the force-update page, which cannot be
      // popped, that left nowhere to go.
      if (opened.type != ResultType.done) {
        if (kDebugMode) {
          debugPrint(
            '[UpdateChecker] installer did not open: ${opened.type} '
            '${opened.message}',
          );
        }
        await _deleteQuietly(path);
        await _failInstall(
          navigator,
          controller,
          'update.install_not_opened'.tr(),
          downloadUrl: uri.toString(),
        );
        return;
      }
      controller.close();
    } on DioException catch (e) {
      if (path != null) await _deleteQuietly(path);
      if (kDebugMode) debugPrint('[UpdateChecker] APK download failed: $e');
      await _failInstall(
        navigator,
        controller,
        'update.install_download_failed'.tr(),
        downloadUrl: uri.toString(),
      );
    } catch (e) {
      if (path != null) await _deleteQuietly(path);
      if (kDebugMode) debugPrint('[UpdateChecker] APK install failed: $e');
      await _failInstall(navigator, controller, 'general.error'.tr());
    }
  }

  /// Ends a failed update with the reason said out loud.
  ///
  /// The progress dialog closes itself the moment the controller is finished
  /// and never paints the message it was handed, so every failure here used to
  /// end as a dialog disappearing — and because a forced update runs on a page
  /// that refuses to pop, the viewer was then stuck looking at an Update button
  /// that had already silently failed. [downloadUrl] adds the way out that
  /// remains when this app cannot install the file itself: fetching it in the
  /// browser, where the download manager hands it to the installer instead.
  Future<void> _failInstall(
    NavigatorState navigator,
    InstallProgressController controller,
    String message, {
    String? downloadUrl,
  }) async {
    controller.fail(message);
    if (!navigator.mounted) return;
    final openBrowser = await showDialog<bool>(
      context: navigator.context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'update.install_failed'.tr(),
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: Text(
          message,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
        actions: [
          if (downloadUrl != null)
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                'update.download_in_browser'.tr(),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _accent),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text('general.close'.tr()),
          ),
        ],
      ),
    );
    if (openBrowser == true && downloadUrl != null) {
      try {
        await _openExternal(downloadUrl);
      } catch (e) {
        if (kDebugMode) debugPrint('[UpdateChecker] browser open failed: $e');
      }
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }

  Future<void> _openExternal(String url) async {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  bool _isSnoozed() {
    final box = Hive.box(AppConstants.settingsBox);
    final ts = box.get(_snoozeKey);
    if (ts is! int) return false;
    return DateTime.now().millisecondsSinceEpoch < ts;
  }

  Future<void> _snooze() async {
    final box = Hive.box(AppConstants.settingsBox);
    final until = DateTime.now().add(_snoozeDuration).millisecondsSinceEpoch;
    await box.put(_snoozeKey, until);
  }
}
