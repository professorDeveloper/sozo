import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:soplay/core/ui/desktop_input.dart';
import 'package:soplay/features/social/presentation/conduct.dart';

class CommentCompose extends StatefulWidget {
  /// The server's limit, in UTF-16 units: an emoji counts as two or more.
  static const int maxLength = 250;

  const CommentCompose({
    super.key,
    required this.onSubmit,
    required this.enabled,
    required this.submitting,
    this.replyTarget,
    this.editTarget,
    this.initialText = '',
    this.onCancel,
    this.spoiler,
  });

  final Future<void> Function(String text) onSubmit;
  final bool enabled;
  final bool submitting;
  final String? replyTarget;
  final String? editTarget;
  final String initialText;
  final VoidCallback? onCancel;

  /// When set, a Spoiler toggle sits beside Send and drives this.
  final ValueNotifier<bool>? spoiler;

  @override
  State<CommentCompose> createState() => _CommentComposeState();
}

class _CommentComposeState extends State<CommentCompose> {
  late TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
    if (widget.replyTarget != null || widget.editTarget != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _focus.requestFocus(),
      );
    }
  }

  @override
  void didUpdateWidget(covariant CommentCompose old) {
    super.didUpdateWidget(old);
    if (widget.editTarget != old.editTarget ||
        widget.initialText != old.initialText) {
      _controller.text = widget.initialText;
      _controller.selection = TextSelection.collapsed(
        offset: widget.initialText.length,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty || widget.submitting) return;
    if (!await agreesToConduct(context) || !mounted) return;
    await widget.onSubmit(text);
    if (!mounted) return;
    _controller.clear();
    _focus.unfocus();
  }

  Widget? _counter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) {
    final used = _controller.text.length;
    if (used < CommentCompose.maxLength - 50) return null;
    return Text(
      '$used/${CommentCompose.maxLength}',
      style: const TextStyle(color: AppColors.textHint, fontSize: 11),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hint = widget.editTarget != null
        ? 'comments.edit_hint'.tr()
        : widget.replyTarget != null
            ? 'comments.reply_hint'.tr()
            : 'comments.comment_hint'.tr();

    return Material(
      color: AppColors.background,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          8,
          12,
          MediaQuery.viewInsetsOf(context).bottom + 8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.replyTarget != null || widget.editTarget != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4),
                child: Row(
                  children: [
                    Icon(
                      widget.editTarget != null
                          ? Icons.edit_rounded
                          : Icons.reply_rounded,
                      color: AppColors.textHint,
                      size: 14,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.editTarget != null
                            ? 'comments.editing'.tr()
                            : 'comments.replying_to'
                                .tr(args: ['${widget.replyTarget}']),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textHint,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: widget.onCancel,
                      tooltip: 'general.cancel'.tr(),
                      constraints: const BoxConstraints.tightFor(
                        width: 44,
                        height: 44,
                      ),
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.close_rounded,
                        color: AppColors.textHint,
                        size: 16,
                      ),
                    ),
                  ],
                ),
              ),
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border, width: 0.6),
              ),
              padding: const EdgeInsetsDirectional.only(start: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      focusNode: _focus,
                      enabled: widget.enabled && !widget.submitting,
                      maxLines: 4,
                      minLines: 1,
                      maxLength: CommentCompose.maxLength,
                      inputFormatters: const [_Utf16Limit()],
                      buildCounter: _counter,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: widget.enabled
                            ? hint
                            : 'comments.sign_in_to_comment'.tr(),
                        hintStyle: const TextStyle(
                          color: AppColors.textHint,
                          fontSize: 13,
                        ),
                        border: InputBorder.none,
                        isCollapsed: true,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (widget.spoiler != null) ...[
                    _SpoilerToggle(
                      value: widget.spoiler!,
                      enabled: widget.enabled && !widget.submitting,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Semantics(
                    button: true,
                    child: Tooltip(
                      message: 'support.send'.tr(),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          mouseCursor: clickCursor,
                          onTap: widget.enabled && !widget.submitting
                              ? _submit
                              : null,
                          customBorder: const CircleBorder(),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Ink(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: widget.enabled && !widget.submitting
                                    ? AppColors.primary
                                    : AppColors.surfaceVariant,
                                shape: BoxShape.circle,
                              ),
                              child: widget.submitting
                                  ? const Padding(
                                      padding: EdgeInsets.all(8),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.send_rounded,
                                      color: Colors.white,
                                      size: 16,
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Utf16Limit extends TextInputFormatter {
  const _Utf16Limit();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length <= CommentCompose.maxLength) return newValue;
    // By whole characters, so an emoji is never cut in half.
    var text = newValue.text.characters;
    while (text.string.length > CommentCompose.maxLength) {
      text = text.skipLast(1);
    }
    return TextEditingValue(
      text: text.string,
      selection: TextSelection.collapsed(offset: text.string.length),
    );
  }
}

class _SpoilerToggle extends StatelessWidget {
  const _SpoilerToggle({required this.value, required this.enabled});

  final ValueNotifier<bool> value;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: value,
      builder: (context, on, _) {
        final color = on ? AppColors.primary : AppColors.textHint;
        return Semantics(
          toggled: on,
          button: true,
          child: InkWell(
            mouseCursor: clickCursor,
            onTap: enabled ? () => value.value = !on : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              height: 28,
              margin: const EdgeInsets.symmetric(vertical: 8),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: on
                    ? AppColors.primary.withValues(alpha: 0.15)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: color, width: 0.8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    on
                        ? Icons.visibility_off_rounded
                        : Icons.visibility_outlined,
                    size: 13,
                    color: color,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'comments.spoiler'.tr(),
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
