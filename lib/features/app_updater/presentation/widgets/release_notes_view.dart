import 'package:flutter/material.dart';
import 'package:intl/intl.dart' as intl;
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/features/app_updater/presentation/release_notes.dart';

/// What is new, set as a short post.
class ReleaseNotesView extends StatelessWidget {
  const ReleaseNotesView({super.key, required this.text});

  final String text;

  static const _body = TextStyle(
    color: AppColors.textSecondary,
    fontSize: 14.5,
    height: 1.42,
  );
  static const _lead = TextStyle(
    color: AppColors.textPrimary,
    fontWeight: FontWeight.w700,
  );

  @override
  Widget build(BuildContext context) {
    final lines = readReleaseNotes(text);
    return Directionality(
      // Notes are written in one language, whichever the app speaks.
      textDirection: intl.Bidi.detectRtlDirectionality(text)
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, line) in lines.indexed) ...[
            if (i > 0) SizedBox(height: _gap(lines[i - 1], line)),
            _line(line),
          ],
        ],
      ),
    );
  }

  static double _gap(NoteLine before, NoteLine line) => switch (line.kind) {
    NoteKind.heading => 20,
    _ when before.kind == NoteKind.tagline => 14,
    NoteKind.bullet => 9,
    _ => line.apart || before.kind == NoteKind.bullet ? 12 : 4,
  };

  static Widget _line(NoteLine line) {
    final words = Text.rich(
      TextSpan(
        children: [
          for (final span in line.spans)
            TextSpan(text: span.text, style: span.strong ? _lead : null),
        ],
      ),
      style: switch (line.kind) {
        NoteKind.tagline => _lead.copyWith(fontSize: 16.5, height: 1.35),
        NoteKind.heading => _lead.copyWith(fontSize: 15.5, height: 1.35),
        _ => _body,
      },
    );
    if (line.kind != NoteKind.bullet) return words;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        ExcludeSemantics(
          child: Text('•', style: _body.copyWith(color: AppColors.textHint)),
        ),
        const SizedBox(width: 10),
        Expanded(child: words),
      ],
    );
  }
}
