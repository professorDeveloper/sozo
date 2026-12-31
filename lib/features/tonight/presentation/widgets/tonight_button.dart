import 'package:flutter/material.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';

/// The page's capsule: white for the one main action, translucent for the
/// rest.
class TonightCapsule extends StatelessWidget {
  const TonightCapsule({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.main = false,
    this.autofocus = false,
  });

  static const double height = 48;

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool main;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final button = TextButton.icon(
      onPressed: onTap,
      autofocus: autofocus && !isTvPlatform,
      icon: Icon(icon, size: main ? 24 : 20),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: TextButton.styleFrom(
        backgroundColor: main
            ? Colors.white
            : Colors.white.withValues(alpha: 0.18),
        foregroundColor: main ? Colors.black : AppColors.textPrimary,
        minimumSize: const Size(0, height),
        padding: const EdgeInsetsDirectional.only(start: 18, end: 22),
        shape: const StadiumBorder(),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
    );
    return _onTv(button, label: label, onTap: onTap, autofocus: autofocus);
  }
}

class TonightRound extends StatelessWidget {
  const TonightRound({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;

  /// Null: there, and out of use.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final button = IconButton(
      onPressed: onTap,
      tooltip: label,
      constraints: const BoxConstraints.tightFor(
        width: TonightCapsule.height,
        height: TonightCapsule.height,
      ),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.18),
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
        foregroundColor: AppColors.textPrimary,
        disabledForegroundColor: AppColors.textHint,
        shape: const CircleBorder(),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon),
    );
    return _onTv(button, label: label, onTap: onTap);
  }
}

Widget _onTv(
  Widget button, {
  required String label,
  required VoidCallback? onTap,
  bool autofocus = false,
}) {
  if (!isTvPlatform) return button;
  return Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    onTap: onTap,
    excludeSemantics: true,
    child: TvFocusable(
      onPressed: onTap ?? () {},
      autofocus: autofocus,
      borderRadius: TonightCapsule.height / 2,
      child: ExcludeFocus(child: IgnorePointer(child: button)),
    ),
  );
}
