import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/storage/hive_service.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_bloc.dart';
import 'package:soplay/features/home/presentation/bloc/home/home_event.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_bloc.dart';
import 'package:soplay/features/profile/presentation/bloc/provider_event.dart';

/// The 18+ opt-in, in one place because it was in two and they disagreed.
///
/// Settings asked the viewer to confirm their age before turning it on and
/// then rebuilt both the source picker and Home. Sources → Manga flipped the
/// same stored flag with no prompt at all and rebuilt only the picker. So the
/// age gate was reachable around, and whichever switch the viewer found second
/// behaved differently from the one they found first.
///
/// Neither half is optional. The prompt is what an app store asks to see on a
/// switch that reveals adult sources; the double refresh is what makes the
/// switch look like it did anything, since the picker and the backend's
/// catalogue are two different lists and only one of them is on screen.
///
/// Turning the setting OFF never prompts — nobody needs permission to see
/// less.
Future<bool> confirmAdultOptIn(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('profile.adult_confirm_title'.tr()),
        content: Text('profile.adult_confirm_body'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('general.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('profile.adult_confirm_yes'.tr()),
          ),
        ],
      ),
    ) ??
    false;

/// Applies the 18+ choice: confirm when turning on, store it, then rebuild
/// everything built from it.
///
/// Returns false when the viewer backed out of the confirmation, so the caller
/// can leave its switch where it was.
///
/// The two dispatches are wrapped because this runs from pages that are not
/// always under both providers — a Sources page opened from a route of its own
/// has no HomeBloc above it, and a missing bloc must not undo a setting the
/// viewer has already been told is saved.
Future<bool> applyAdultOptIn(BuildContext context, bool value) async {
  if (value && !await confirmAdultOptIn(context)) return false;
  await getIt<HiveService>().setShowAdultContent(value);
  if (!context.mounted) return true;
  try {
    context.read<ProviderBloc>().add(const ProviderLoad());
  } catch (_) {}
  try {
    context.read<HomeBloc>().add(HomeLoad(silent: true));
  } catch (_) {}
  return true;
}
