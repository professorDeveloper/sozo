import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/tv/tv.dart';

/// A search field that sits at the top of a list and narrows it.
///
/// On a television it is a row the remote passes over like any other, and
/// only becomes a text field when it is pressed: a real one would raise the
/// keyboard as focus went by.
class InlineSearchField extends StatefulWidget {
  const InlineSearchField({
    super.key,
    required this.hint,
    required this.controller,
  });

  final String hint;

  /// Owned by the page, which reads the query from it.
  final TextEditingController controller;

  @override
  State<InlineSearchField> createState() => _InlineSearchFieldState();
}

class _InlineSearchFieldState extends State<InlineSearchField> {
  final FocusNode _focus = FocusNode();
  final FocusNode _row = FocusNode();
  bool _typing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void dispose() {
    _focus.dispose();
    _row.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (isTvPlatform && _typing && !_focus.hasFocus) {
      setState(() => _typing = false);
    }
  }

  void _startTyping() {
    setState(() => _typing = true);
    _focus.requestFocus();
  }

  void _onSubmitted(String _) {
    if (!isTvPlatform) return;
    setState(() => _typing = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _row.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) => isTvPlatform && !_typing
          ? _tvRow(value.text)
          : _field(value.text.isNotEmpty),
    );
  }

  Widget _tvRow(String text) => Row(
    children: [
      Expanded(
        child: TvFocusable(
          focusNode: _row,
          borderRadius: 12,
          scale: 1.02,
          onPressed: _startTyping,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.search_rounded,
                  color: AppColors.textHint,
                  size: 20,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text.isEmpty ? widget.hint : text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: text.isEmpty
                          ? AppColors.textHint
                          : AppColors.textPrimary,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      if (text.isNotEmpty) ...[
        const SizedBox(width: 10),
        TvFocusable(
          borderRadius: 12,
          onPressed: widget.controller.clear,
          child: const Padding(
            padding: EdgeInsets.all(12),
            child: Icon(Icons.close_rounded, color: AppColors.textHint),
          ),
        ),
      ],
    ],
  );

  Widget _field(bool hasText) {
    final field = TextField(
      controller: widget.controller,
      focusNode: _focus,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      style: const TextStyle(color: AppColors.textPrimary, fontSize: 15),
      onSubmitted: _onSubmitted,
      onTapOutside: (_) => _focus.unfocus(),
      decoration: InputDecoration(
        isDense: true,
        hintText: widget.hint,
        hintStyle: const TextStyle(color: AppColors.textHint, fontSize: 15),
        hintMaxLines: 1,
        filled: true,
        fillColor: AppColors.surface,
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.textHint,
          size: 20,
        ),
        suffixIcon: hasText
            ? IconButton(
                tooltip: 'general.clear'.tr(),
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppColors.textHint,
                  size: 18,
                ),
                onPressed: widget.controller.clear,
              )
            : null,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
    if (!isTvPlatform) return field;
    // A one-line field keeps the arrows to itself, which strands a remote.
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowUp): DirectionalFocusIntent(
          TraversalDirection.up,
        ),
        SingleActivator(LogicalKeyboardKey.arrowDown): DirectionalFocusIntent(
          TraversalDirection.down,
        ),
      },
      child: field,
    );
  }
}
