import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:soplay/features/banners/domain/entities/banner_item.dart';
import 'package:soplay/features/banners/presentation/bloc/banners_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

/// Where [item] leads, or null when it leads nowhere.
Uri? bannerLink(BannerItem item) {
  final uri = Uri.tryParse(item.link?.trim() ?? '');
  return uri == null || !uri.hasScheme ? null : uri;
}

/// Counts a tap on [item] and opens it. One without a link counts nothing.
Future<void> openBanner(BuildContext context, BannerItem item) async {
  final uri = bannerLink(item);
  if (uri == null) return;
  context.read<BannersBloc>().add(BannersClick(item.id));
  final messenger = ScaffoldMessenger.maybeOf(context);
  final failed = 'anilist.browser_failed'.tr();
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {}
  if (!opened) messenger?.showSnackBar(SnackBar(content: Text(failed)));
}
