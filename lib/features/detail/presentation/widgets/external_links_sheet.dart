import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:soplay/core/system/responsive.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/detail/domain/entities/external_links.dart';

/// Where a title can be watched outside the app. [onFindOther] looks for it on
/// another source instead.
Future<void> showExternalLinksSheet(
  BuildContext context, {
  required ExternalLinksException found,
  VoidCallback? onFindOther,
}) => showAdaptiveModal<void>(
  context: context,
  backgroundColor: AppColors.background,
  isScrollControlled: true,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
  ),
  builder: (_) => _ExternalLinksSheet(found: found, onFindOther: onFindOther),
);

class _ExternalLinksSheet extends StatelessWidget {
  const _ExternalLinksSheet({required this.found, this.onFindOther});

  final ExternalLinksException found;
  final VoidCallback? onFindOther;

  Future<void> _open(BuildContext context, ExternalLink link) async {
    final uri = Uri.tryParse(link.url);
    Navigator.of(context).pop();
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final other = onFindOther;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'stremio.external_title'.tr(),
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              found.message,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            Material(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(14),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final link in found.links)
                    ListTile(
                      title: Text(
                        link.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: link.detail.isEmpty
                          ? null
                          : Text(
                              link.detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textHint,
                                fontSize: 12.5,
                              ),
                            ),
                      trailing: const Icon(
                        Icons.open_in_new_rounded,
                        size: 19,
                        color: AppColors.textSecondary,
                      ),
                      onTap: () => _open(context, link),
                    ),
                ],
              ),
            ),
            if (other != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  other();
                },
                icon: const Icon(Icons.swap_horiz_rounded),
                label: Text('player.alt_sources'.tr()),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
