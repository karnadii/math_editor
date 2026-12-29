@Tags(['golden'])
library;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

Future<void> _pump(
  WidgetTester tester,
  MathEditingController controller, {
  MathSelection? selection,
}) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focus),
      ),
    ),
  );
  focus.requestFocus();
  if (selection != null) controller.selection = selection;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
}

void main() {
  testWidgets('caret and empty placeholder state', (tester) async {
    final controller = MathEditingController(initialLatex: r'\frac{}{x^2}');
    await _pump(tester, controller);
    await expectLater(
      find.byType(MathField),
      matchesGoldenFile('goldens/caret_placeholder.png'),
    );
  });

  testWidgets('selection and nested script state', (tester) async {
    final controller = MathEditingController(initialLatex: r'a^{b+c}');
    await _pump(
      tester,
      controller,
      selection: MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    await expectLater(
      find.byType(MathField),
      matchesGoldenFile('goldens/selection_script.png'),
    );
  });

  testWidgets('matrix state', (tester) async {
    final controller = MathEditingController(
      initialLatex: r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
    );
    await _pump(tester, controller);
    await expectLater(
      find.byType(MathField),
      matchesGoldenFile('goldens/matrix.png'),
    );
  });
}
