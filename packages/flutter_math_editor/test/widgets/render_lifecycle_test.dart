import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart' show MathPosition;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

void main() {
  testWidgets('swapping the controller hands over the render box', (
    tester,
  ) async {
    final first = MathEditingController(initialLatex: 'x');
    final second = MathEditingController(initialLatex: 'y');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MathField(controller: first)),
      ),
    );
    await tester.pump();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MathField(controller: second)),
      ),
    );
    await tester.pump();

    // The new controller can navigate vertically through the attached box.
    second.moveCursor(TraversalDirection.down);
    check(second.selection.isCollapsed).isTrue;
    check(second.selection.extent).isA<MathPosition>();
  });

  testWidgets('dry layout and intrinsics report real dimensions', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: MathField(controller: controller)),
      ),
    );
    await tester.pump();

    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    final dry = box.getDryLayout(const BoxConstraints());
    check(dry.width > 0).isTrue;
    check(dry.height > 0).isTrue;
    check(box.computeMinIntrinsicWidth(600) > 0).isTrue;
    check(box.computeMaxIntrinsicWidth(600) > 0).isTrue;
  });
}
