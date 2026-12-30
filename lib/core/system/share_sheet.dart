import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

export 'package:share_plus/share_plus.dart' show XFile;

/// The system's share sheet.
///
/// It is told where on the screen it opens from: an iPad, and an iPhone since
/// iOS 26, shows nothing without that. Taken from a context up front, so it can
/// still be used once that context is gone.
class ShareSheet {
  ShareSheet.of(BuildContext context)
    : _origin = _originOf(context),
      _messenger = ScaffoldMessenger.maybeOf(context);

  final Rect _origin;
  final ScaffoldMessengerState? _messenger;

  /// Copies [text] instead when there is no sheet to be had, and says so with
  /// [copied].
  Future<void> text(String text, {String? subject, String? copied}) async {
    try {
      await Share.share(text, subject: subject, sharePositionOrigin: _origin);
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: text));
      if (_messenger?.mounted != true) return;
      final what =
          copied ??
          (text.contains('://') ? 'detail.link_copied' : 'watch_party.copied');
      _messenger!.showSnackBar(
        SnackBar(content: Text(what.tr()), behavior: SnackBarBehavior.floating),
      );
    }
  }

  /// Throws when it cannot be shared.
  Future<void> files(List<XFile> files, {String? subject, String? text}) =>
      Share.shareXFiles(
        files,
        subject: subject,
        text: text,
        sharePositionOrigin: _origin,
      );

  static Rect _originOf(BuildContext context) {
    final view = View.of(context);
    final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final box = context.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      final from = Rect.fromPoints(
        box.localToGlobal(Offset.zero),
        box.localToGlobal(box.size.bottomRight(Offset.zero)),
      ).intersect(screen.deflate(1));
      // A whole page is nowhere in particular.
      if (from.width >= 1 &&
          from.height >= 1 &&
          from.height < screen.height / 2) {
        return from;
      }
    }
    return Rect.fromCenter(center: screen.center, width: 2, height: 2);
  }
}
