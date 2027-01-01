import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:soplay/core/constants/legal_links.dart';
import 'package:soplay/core/edition/edition.dart';
import 'package:soplay/core/theme/app_colors.dart';
import 'package:url_launcher/url_launcher.dart';

/// "I agree to the Terms and the Privacy Policy", with both of them opening.
///
/// The links are marked `<t>` and `<p>` inside the sentence, because where they
/// stand in it differs from one language to the next.
class TermsNote extends StatefulWidget {
  const TermsNote({super.key, this.open});

  final Future<void> Function(String url)? open;

  @override
  State<TermsNote> createState() => _TermsNoteState();
}

class _TermsNoteState extends State<TermsNote> {
  static final RegExp _link = RegExp('<([tp])>(.*?)</[tp]>');

  late final Map<String, TapGestureRecognizer> _taps = {
    't': TapGestureRecognizer()..onTap = () => _open(LegalLinks.terms),
    'p': TapGestureRecognizer()..onTap = () => _open(LegalLinks.privacy),
  };

  Future<void> _open(String url) async {
    final open = widget.open;
    if (open != null) return open(url);
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  void dispose() {
    for (final tap in _taps.values) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = 'auth.terms_agree'.tr();
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in _link.allMatches(text)) {
      if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start)));
      spans.add(
        TextSpan(
          text: m.group(2),
          recognizer: _taps[m.group(1)],
          style: const TextStyle(
            color: AppColors.textSecondary,
            decoration: TextDecoration.underline,
          ),
        ),
      );
      at = m.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    if (kStoreEdition) spans.add(TextSpan(text: '\n${'edition.conduct'.tr()}'));
    return Text.rich(
      TextSpan(children: spans),
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: AppColors.textHint,
        fontSize: 12.5,
        height: 1.7,
      ),
    );
  }
}
