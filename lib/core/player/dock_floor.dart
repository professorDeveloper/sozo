import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:soplay/core/player/player_dock.dart';

/// Around the app's tab bar, whichever of its styles is on: tells the phone's
/// corner player how tall it is, so the player rests above it.
class DockFloor extends SingleChildRenderObjectWidget {
  const DockFloor({super.key, this.height, required super.child});

  /// Told the same height, for what else has to stay clear of the bar.
  final ValueNotifier<double>? height;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderDockFloor(height);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderDockFloor).notifier = height;
  }
}

class _RenderDockFloor extends RenderProxyBox {
  _RenderDockFloor(this.notifier);

  ValueNotifier<double>? notifier;
  double? _told;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _told) return;
    _told = height;
    // After the frame: the player is laid out above this bar, and its layout
    // may already be done.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!attached) return;
      PlayerDock.instance.reportBar(height);
      notifier?.value = height;
    });
  }
}

/// Holds the floating bar's place in the Scaffold, which is what lifts a
/// message above it. The bar itself is drawn over the page.
class DockRoom extends StatelessWidget {
  const DockRoom({super.key, required this.height});

  final ValueListenable<double>? height;

  @override
  Widget build(BuildContext context) {
    final height = this.height;
    if (height == null) return const SizedBox.shrink();
    return ValueListenableBuilder<double>(
      valueListenable: height,
      builder: (context, value, _) => SizedBox(height: value),
    );
  }
}
