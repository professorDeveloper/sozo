import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import 'package:soplay/core/di/injection.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/detail/data/title_synopsis.dart';
import 'package:soplay/features/detail/domain/entities/detail_entity.dart';

/// What the title is about, in the viewer's language when TMDB has it so.
class DetailSynopsis extends StatefulWidget {
  const DetailSynopsis({super.key, required this.detail});

  final DetailEntity detail;

  @override
  State<DetailSynopsis> createState() => _DetailSynopsisState();
}

class _DetailSynopsisState extends State<DetailSynopsis> {
  String? _language;
  String? _translated;
  bool _original = false;
  int _finds = 0;

  int? get _tmdbId => widget.detail.record?.tmdbId ?? widget.detail.tmdbId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final language = context.locale.languageCode;
    if (language == _language) return;
    _language = language;
    _find();
  }

  @override
  void didUpdateWidget(DetailSynopsis old) {
    super.didUpdateWidget(old);
    final before = old.detail.record?.tmdbId ?? old.detail.tmdbId;
    if (before != _tmdbId ||
        old.detail.isSerial != widget.detail.isSerial ||
        old.detail.title != widget.detail.title ||
        old.detail.description != widget.detail.description) {
      _find();
    }
  }

  void _find() {
    final find = ++_finds;
    _translated = null;
    final id = _tmdbId;
    final language = _language;
    final own = widget.detail.description.trim();
    if (id == null || language == null || language == 'en') return;
    if (own.isNotEmpty &&
        (!TitleSynopsis.isEnglish(own) ||
            TitleSynopsis.isLaterSeason(widget.detail.title))) {
      return;
    }
    final synopsis = getIt<TitleSynopsis>();
    final isTv = widget.detail.isSerial;
    final held = synopsis.held(language, tmdbId: id, isTv: isTv);
    if (held != null) {
      _translated = held;
      return;
    }
    unawaited(
      synopsis.load(language, tmdbId: id, isTv: isTv).then((text) {
        if (!mounted || find != _finds) return;
        if (text != null && text.isNotEmpty) setState(() => _translated = text);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final own = widget.detail.description.trim();
    final translated = _translated ?? '';
    final text = translated.isEmpty || _original ? own : translated;
    if (text.isEmpty && translated.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExpandableText(text: text.isEmpty ? translated : text),
          if (translated.isNotEmpty && own.isNotEmpty)
            _Swap(
              original: _original,
              onTap: () => setState(() => _original = !_original),
            ),
        ],
      ),
    );
  }
}

class _Swap extends StatelessWidget {
  const _Swap({required this.original, required this.onTap});

  final bool original;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: AppColors.textSecondary,
      minimumSize: const Size(0, 44),
      padding: EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
    ),
    icon: const Icon(Icons.translate_rounded, size: 15),
    label: Text(
      (original ? 'detail.show_translation' : 'manga.translate_show_original')
          .tr(),
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
  );
}

/// A few lines of [text], and all of it on a tap.
class ExpandableText extends StatefulWidget {
  const ExpandableText({super.key, required this.text});
  final String text;

  @override
  State<ExpandableText> createState() => ExpandableTextState();
}

class ExpandableTextState extends State<ExpandableText> {
  static const int _collapsedLines = 3;
  static const TextStyle _style = TextStyle(
    color: AppColors.textSecondary,
    fontSize: 13,
    height: 1.5,
  );

  bool _expanded = false;

  bool _overflows(BuildContext context, double maxWidth) {
    final painter = TextPainter(
      text: TextSpan(text: widget.text, style: _style),
      maxLines: _collapsedLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final exceeded = painter.didExceedMaxLines;
    painter.dispose();
    return exceeded;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => _build(context, constraints.maxWidth),
    );
  }

  Widget _build(BuildContext context, double maxWidth) {
    // Without this the synopsis was clamped to three lines with an ellipsis and
    // nothing said it could be opened, so most of the plot was unreachable.
    final clamped = maxWidth.isFinite && _overflows(context, maxWidth);
    final body = AnimatedSize(
      duration: const Duration(milliseconds: 180),
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.text,
            maxLines: _expanded ? null : _collapsedLines,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: _style,
          ),
          if (clamped || _expanded) ...[
            const SizedBox(height: 4),
            Text(
              _expanded ? 'detail.show_less'.tr() : 'detail.show_more'.tr(),
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );

    // Android TV: the synopsis is clamped to three lines and tapping is the
    // only way to expand it, so without a focus stop the plot is unreadable on
    // a television. No scale — growing a paragraph under the ring looks wrong;
    // the ring alone marks it.
    if (isTvPlatform) {
      return TvFocusable(
        onPressed: () => setState(() => _expanded = !_expanded),
        borderRadius: 8,
        scale: 1.0,
        child: body,
      );
    }

    if (!clamped && !_expanded) return body;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          mouseCursor: clickCursor,
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(8),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.white.withValues(alpha: 0.14),
          child: body,
        ),
      ),
    );
  }
}
