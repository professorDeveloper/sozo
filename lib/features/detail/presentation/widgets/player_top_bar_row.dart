import 'package:flutter/widgets.dart';

/// The player's top bar on its side: [title] gets whatever [actions] leave,
/// and those at most five sevenths. Two flexible halves cut the title off
/// after twenty letters beside an empty third of the bar. Upright the title
/// has a line of its own.
class PlayerTopBarRow extends StatelessWidget {
  const PlayerTopBarRow({
    super.key,
    required this.portrait,
    required this.leading,
    required this.title,
    required this.actions,
  });

  final bool portrait;
  final List<Widget> leading;
  final Widget title;
  final Widget actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        ...leading,
        if (portrait)
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: actions,
            ),
          )
        else ...[
          Expanded(child: title),
          const SizedBox(width: 12),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * 5 / 7),
            child: actions,
          ),
        ],
      ],
    ),
  );
}
