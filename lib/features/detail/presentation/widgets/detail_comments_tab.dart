import 'package:flutter/material.dart';
import 'package:soplay/features/comments/presentation/widgets/comments_panel.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_strip.dart';

class DetailCommentsTab extends StatelessWidget {
  const DetailCommentsTab({
    super.key,
    required this.provider,
    required this.contentUrl,
  });

  final String provider;
  final String contentUrl;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final padding = MediaQuery.paddingOf(context);
    // The same arithmetic the page itself does for the pane's minimum height,
    // including the 36 of sliver padding above and gap below — this panel has
    // to fill what is left of the window, and a strip height borrowed from the
    // framework (48) rather than the real one (49) left it a point too tall.
    final tabsArea = padding.top + kToolbarHeight + DetailTabStrip.height + 36;
    final height = (size.height - tabsArea - padding.bottom).clamp(
      320.0,
      double.infinity,
    );
    return SizedBox(
      height: height,
      child: CommentsPanel(provider: provider, contentUrl: contentUrl),
    );
  }
}
