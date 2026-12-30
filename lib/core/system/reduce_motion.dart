import 'dart:ui' show AccessibilityFeatures;

import 'package:flutter/widgets.dart';

/// Whether the person has asked their device for less movement. iOS says so
/// in a flag of its own, which [MediaQueryData.disableAnimations] leaves out.
bool wantsLessMotion(AccessibilityFeatures features) =>
    features.disableAnimations || features.reduceMotion;

/// Puts that answer where the whole app reads it:
/// [MediaQuery.disableAnimationsOf].
class ReduceMotionScope extends StatefulWidget {
  const ReduceMotionScope({super.key, required this.child});

  final Widget child;

  @override
  State<ReduceMotionScope> createState() => _ReduceMotionScopeState();
}

class _ReduceMotionScopeState extends State<ReduceMotionScope>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAccessibilityFeatures() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final features =
        WidgetsBinding.instance.platformDispatcher.accessibilityFeatures;
    return MediaQuery(
      data: media.copyWith(
        disableAnimations: media.disableAnimations || wantsLessMotion(features),
      ),
      child: widget.child,
    );
  }
}
