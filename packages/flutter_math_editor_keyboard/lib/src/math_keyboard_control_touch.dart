/// Room for a finger around the controls that float between the keys.
///
/// The engine gives such a control the touches on its circle and those in the
/// gap around it to the keys, though nothing is drawn there. A small control
/// would be hard to hit that way.
library;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding;

import 'math_keyboard_controls.dart' show ControlCut;

/// Gives a control of the keyboard in [child] the touches close around it.
class ControlTouchAreas extends SingleChildRenderObjectWidget {
  /// Watches the keys of [cuts].
  const ControlTouchAreas({super.key, required this.cuts, super.child});

  /// The keys around a control, each marked by a `HeldKeyTarget`.
  final Map<KeyBinding, List<ControlCut>> cuts;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderControlTouchAreas(cuts);

  @override
  void updateRenderObject(
    BuildContext context,
    // ignore: library_private_types_in_public_api
    _RenderControlTouchAreas renderObject,
  ) => renderObject.cuts = cuts;
}

class _RenderControlTouchAreas extends RenderProxyBox {
  _RenderControlTouchAreas(this.cuts);

  Map<KeyBinding, List<ControlCut>> cuts;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      super.hitTest(result, position: _onControl(position) ?? position);

  /// The point of a control that a touch at [position], on the key next to it,
  /// is meant for.
  Offset? _onControl(Offset position) {
    if (cuts.isEmpty) return null;
    final probe = BoxHitTestResult();
    if (!super.hitTest(probe, position: position)) return null;
    for (final entry in probe.path) {
      final target = entry.target;
      if (target is! RenderMetaData) continue;
      for (final cut in cuts[target.metaData] ?? const <ControlCut>[]) {
        final center = target.localToGlobal(
          cut.center.scale(target.size.width, target.size.height),
          ancestor: this,
        );
        final away = position - center;
        final distance = away.distance;
        if (distance > cut.touchDiameter / 2 || distance == 0) continue;
        return center + away * (0.45 * cut.diameter / distance);
      }
    }
    return null;
  }
}
