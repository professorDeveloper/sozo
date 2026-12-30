import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Gives a small control the 44 points a thumb needs without drawing it any
/// larger: a touch beside it lands on its middle.
class TapArea extends SingleChildRenderObjectWidget {
  const TapArea({super.key, required Widget super.child});

  static const double size = 44;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderTapArea();
}

class _RenderTapArea extends RenderShiftedBox {
  _RenderTapArea() : super(null);

  static double _atLeast(double extent) => math.max(extent, TapArea.size);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _atLeast(child!.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _atLeast(child!.getMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) =>
      _atLeast(child!.getMinIntrinsicHeight(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      _atLeast(child!.getMaxIntrinsicHeight(width));

  Size _sizeAround(Size inner, BoxConstraints constraints) => constraints
      .constrain(Size(_atLeast(inner.width), _atLeast(inner.height)));

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeAround(child!.getDryLayout(constraints.loosen()), constraints);

  @override
  void performLayout() {
    final child = this.child!;
    child.layout(constraints.loosen(), parentUsesSize: true);
    size = _sizeAround(child.size, constraints);
    (child.parentData! as BoxParentData).offset = Alignment.center.alongOffset(
      size - child.size as Offset,
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    if (super.hitTest(result, position: position)) return true;
    final center = child!.size.center(Offset.zero);
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(center),
      position: center,
      hitTest: (result, _) => child!.hitTest(result, position: center),
    );
  }
}
