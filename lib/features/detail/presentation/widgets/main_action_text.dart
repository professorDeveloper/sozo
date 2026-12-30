import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/format/duration_text.dart';
import 'package:soplay/core/format/episode_place.dart';
import 'package:soplay/features/detail/domain/main_action.dart';

/// How [MainAction] reads on the button, in the collapsed bar and in the menu
/// of a poster.
extension MainActionText on MainAction {
  IconData get icon {
    if (reader) return Icons.menu_book_rounded;
    return kind == MainActionKind.again
        ? Icons.replay_rounded
        : Icons.play_arrow_rounded;
  }

  String get label {
    if (kind == MainActionKind.start || kind == MainActionKind.again) {
      return shortLabel;
    }
    final place = this.place;
    if (reader && place == null) {
      return kind == MainActionKind.next
          ? 'manga.next_chapter'.tr()
          : 'home.continue_reading'.tr();
    }
    if (place != null) {
      final chapter = reader ? plainChapterNumber(place) : null;
      return chapter != null
          ? 'detail.continue_ch'.tr(args: [chapter])
          : '${'detail.continue_watching'.tr()} · ${episodePlaceText(place)}';
    }
    return episode == null
        ? 'detail.continue_watching'.tr()
        : 'detail.continue_ep'.tr(args: ['$episode']);
  }

  /// For the collapsed bar, where there is room for a word or two.
  String get shortLabel => switch (kind) {
    MainActionKind.again =>
      (reader ? 'detail.read_again' : 'detail.watch_again').tr(),
    _ when reader => 'detail.read'.tr(),
    MainActionKind.start => 'detail.play'.tr(),
    MainActionKind.resume ||
    MainActionKind.next => 'detail.continue_watching'.tr(),
  };

  /// The line under the button, or empty.
  String get caption {
    if (kind == MainActionKind.next) {
      if (!reader) return 'home.next_episode'.tr();
      return place == null ? '' : 'manga.next_chapter'.tr();
    }
    final left = this.left;
    if (left != null && left > const Duration(seconds: 30)) {
      return 'detail.time_left'.tr(args: [durationText(left)]);
    }
    return reader || progress <= 0
        ? ''
        : 'detail.watched_pct'.tr(args: ['${(progress * 100).round()}']);
  }
}
