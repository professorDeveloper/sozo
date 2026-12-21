import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:soplay/core/player/player_dock.dart';

/// Around the app's tab bar, whichever of its styles is on: tells the phone's
/// corner player how tall it is, so the player rests above it.
class DockFloor extends SingleChildRenderObjectWidget {
  const DockFloor({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDockFloor();
}

class _RenderDockFloor extends RenderProxyBox {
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
      if (attached) PlayerDock.instance.reportBar(height);
    });
  }
}
