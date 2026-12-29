@Tags(['golden'])
library;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart' show RawLatexNode;

Future<void> _pumpRawField(WidgetTester tester) async {
  final controller = MathEditingController(initialLatex: r'\mathbb{R}');
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focus),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  final raw = controller.document.root.children.single as RawLatexNode;
  final hit = box.hitMap.hitBoxes.firstWhere(
    (candidate) => candidate.ref.nodeId == raw.id,
  );
  final point = box.localToGlobal(hit.rect.center);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

void main() {
  testWidgets('raw LaTeX source editing state', (tester) async {
    await _pumpRawField(tester);
    await expectLater(
      find.byType(MathField),
      matchesGoldenFile('goldens/raw_latex_source.png'),
    );
  });
}
