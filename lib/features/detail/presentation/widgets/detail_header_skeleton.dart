import 'package:flutter/material.dart';

import 'detail_header_layout.dart';

/// The placeholders for DetailContentHeader, in the order it lays them out:
/// meta line, Play, actions, synopsis, genres. Out of that order Play moves
/// when the real header arrives, under a finger already aiming at it.
class DetailHeaderSkeleton extends StatelessWidget {
  const DetailHeaderSkeleton({super.key, this.meta = true});

  /// False when something else stands in the meta line's place.
  final bool meta;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (meta) const DetailMetaRoom(child: _Block(width: 160, height: 13)),
          _Block(
            key: const ValueKey('play-placeholder'),
            width: detailButtonWidth(context, wide: kDetailPlayWidth),
            height: kDetailMainHeight,
            radius: kDetailMainHeight / 2,
          ),
          const SizedBox(height: 16),
          const Row(
            children: [
              SizedBox(width: 17),
              _Block(width: 50, height: 50, radius: 25),
              SizedBox(width: 34),
              _Block(width: 50, height: 50, radius: 25),
              SizedBox(width: 34),
              _Block(width: 50, height: 50, radius: 25),
            ],
          ),
          const SizedBox(height: 38),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kDetailTextWidth),
            // Three bars over the synopsis' three collapsed line boxes: 13pt
            // at height 1.5, so ~19.5pt of line per bar-and-gap.
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Block(width: double.infinity, height: 12),
                SizedBox(height: 11),
                _Block(width: double.infinity, height: 12),
                SizedBox(height: 11),
                _Block(width: 220, height: 12),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Row(
            children: [
              _Block(width: 62, height: 40, radius: 20),
              SizedBox(width: 6),
              _Block(width: 84, height: 40, radius: 20),
              SizedBox(width: 6),
              _Block(width: 70, height: 40, radius: 20),
            ],
          ),
        ],
      ),
    );
  }
}

/// The room the meta line takes, with the gaps around it, at any text size.
class DetailMetaRoom extends StatelessWidget {
  const DetailMetaRoom({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: AlignmentDirectional.centerStart,
    children: [
      const ExcludeSemantics(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Text(' ', style: kDetailMetaStyle),
        ),
      ),
      child,
    ],
  );
}

/// A plain box: the sweep comes from the one ShimmerWrapper around the page.
class _Block extends StatelessWidget {
  const _Block({
    super.key,
    required this.width,
    required this.height,
    this.radius = 6,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}
