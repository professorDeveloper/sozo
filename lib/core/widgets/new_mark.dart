import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/system/whats_new.dart';
import 'package:soplay/core/theme/app_colors.dart';

/// The NEW mark beside the name of what leads to one of [ids], until the
/// viewer has opened it.
class NewBadge extends StatelessWidget {
  const NewBadge(this.ids, {super.key});

  final List<String> ids;

  @override
  Widget build(BuildContext context) => _WhileNew(
    ids: ids,
    child: Container(
      margin: const EdgeInsetsDirectional.only(start: 7),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        'general.new_badge'.tr(),
        style: TextStyle(
          color: AppColors.onPrimary,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    ),
  );
}

/// [NewBadge] where there is no room for the word.
class NewDot extends StatelessWidget {
  const NewDot(this.ids, {super.key});

  final List<String> ids;

  @override
  Widget build(BuildContext context) => _WhileNew(
    ids: ids,
    child: Container(
      margin: const EdgeInsetsDirectional.only(start: 6),
      width: 6,
      height: 6,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
      ),
    ),
  );
}

class _WhileNew extends StatelessWidget {
  const _WhileNew({required this.ids, required this.child});

  final List<String> ids;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: WhatsNew.revision,
    builder: (_, _, _) =>
        WhatsNew.anyNew(ids) ? child : const SizedBox.shrink(),
  );
}
