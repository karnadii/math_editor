/// Vertical enablement without an attached render box.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/math_actions.dart';
import 'package:flutter_math_editor/src/input/math_input_facade.dart';
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;

void main() {
  test('unattached Up/Down uses core structural candidates', () {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    final fraction = controller.document.root.children.single as FractionNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 0,
      ),
    );
    final delegate = MathInputDelegate(
      controller: controller,
      clipboard: InMemoryMathClipboard(),
    );
    final actions = mathInputActions(delegate);
    final move = actions[MathMoveIntent]!;

    check(ControllerHostBinding.of(controller).hasGeometry).isFalse;
    check(move.isEnabled(const MathMoveIntent(TraversalDirection.down))).isTrue;
    check(move.isEnabled(const MathMoveIntent(TraversalDirection.up))).isFalse;
  });
}
