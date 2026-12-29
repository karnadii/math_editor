import 'package:flutter/widgets.dart' show Key, Offset;
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart'
    show mathSelectionBaseHandleKey;
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditable, RenderMathEditableBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart' show MathSelection;

/// Drags [grip] so that its end of [selection] arrives at the global [point].
///
/// The grip hangs below the formula, so the finger moves as far as the end
/// does and is never on [point] itself.
Future<void> dragGripTo(
  WidgetTester tester,
  Key grip,
  Offset point, {
  required MathSelection selection,
}) async {
  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  final end = grip == mathSelectionBaseHandleKey
      ? selection.base
      : selection.extent;
  final from = box.localToGlobal(box.hitMap.caretRect(end).centerLeft);
  final finger = tester.getCenter(find.byKey(grip));
  final gesture = await tester.startGesture(finger);
  // Past the drag slop first, as a finger does.
  await gesture.moveBy(const Offset(30, 30));
  await tester.pump();
  await gesture.moveTo(finger + (point - from));
  await tester.pump();
  await gesture.up();
  await tester.pump();
}
