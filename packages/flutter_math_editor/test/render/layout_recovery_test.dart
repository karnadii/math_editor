import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/box_painter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show RuleNode;
import 'package:material_ui/material_ui.dart';

void main() {
  test('degenerate dashed hit shapes are empty or bounded', () {
    final painter = MathBoxPainter(20);
    addTearDown(painter.dispose);
    for (final height in [0.0, -1.0, double.infinity, double.nan]) {
      final rule = RuleNode(width: 1, height: height, isDashed: true);
      check(painter.ruleHitShapes(rule, 0, 20, line: 0)).isEmpty;
    }
    const thin = RuleNode(width: 1e-12, height: 1, isDashed: true);
    final shapes = painter.ruleHitShapes(thin, 0, 20, line: 0);
    check(shapes.length).equals(4096);
  });

  for (final source in [
    r'x^{2}+\rule{1000001em}{1em}',
    r'x^{2}+\genfrac{┌}{}{}{}{x}{y}',
    r'x^{\rule{800000em}{1em}}',
    r'\frac{a}{\rule{800000em}{1em}}',
    r'x+\begin{array}{:c}\end{array}',
    r'x+\begin{matrix}\hdashline\end{matrix}',
    r'\begin{array}{c:c}a&b\\[-3em]c&d\end{array}',
    r'\begin{matrix}\hdashline\kern0.000000000001em\end{matrix}',
    r'\rule{1000001em}{1em}',
    r'\genfrac{┌}{}{}{}{x}{y}',
  ]) {
    testWidgets('view and field safely lay out $source', (tester) async {
      final controller = MathEditingController(initialLatex: source);
      addTearDown(controller.dispose);
      final original = controller.latex;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                MathView(source),
                MathField(controller: controller),
              ],
            ),
          ),
        ),
      );
      check(tester.takeException()).isNull;
      check(controller.latex).equals(original);
    });
  }

  for (final source in ['a\u0000b', '\u0007', '\uD800', 'x+\uDFFF']) {
    testWidgets('MathView never throws on control chars or surrogates', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: MathView(source))),
      );
      check(tester.takeException()).isNull;
    });
  }
}
