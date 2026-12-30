import 'package:flutter/material.dart';
import 'package:soplay/features/comments/data/linked_threads.dart';
import 'package:soplay/features/comments/domain/comment_thread.dart';
import 'package:soplay/features/comments/presentation/widgets/comments_panel.dart';
import 'package:soplay/features/detail/domain/entities/record_info.dart';
import 'package:soplay/features/detail/presentation/widgets/detail_tab_strip.dart';

class DetailCommentsTab extends StatelessWidget {
  const DetailCommentsTab({
    super.key,
    required this.provider,
    required this.contentUrl,
    this.record,
  });

  final String provider;
  final String contentUrl;

  /// On a catalogue's page: comments are written under the catalogue's own
  /// address, which stays the same whichever source is found.
  final RecordInfo? record;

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

    final CommentThread page = (provider: provider, contentUrl: contentUrl);
    final id = record?.catalogueId;
    final url = record?.contentUrl;
    final own = id != null && url != null && url.isNotEmpty
        ? (provider: id, contentUrl: url)
        : page;
    return SizedBox(
      height: height,
      child: CommentsPanel(
        provider: own.provider,
        contentUrl: own.contentUrl,
        also: own == page ? linkedThreads(page) : [page],
      ),
    );
  }
}
