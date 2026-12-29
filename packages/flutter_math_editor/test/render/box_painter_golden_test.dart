@Tags(['golden'])
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// Linux-only goldens for the ported box painter.
///
/// Every expression is one line of
/// `packages/math_editor_core/test/fixtures/latex_corpus.txt`. `dart_test.yaml`
/// skips this tag on hosts other than Linux because font rasterization differs
/// by operating system.
void main() {
  // (corpus expression, stable golden file stem)
  const cases = <(String, String)>[
    (r'x+y', '01_x_plus_y'),
    (r'\frac{a}{b}', '02_frac'),
    (r'\sqrt{x}', '03_sqrt'),
    (r'x_i^2', '04_scripts'),
    (r'\left(\frac{a}{b}\right)', '05_delimiters'),
    (r'\sum_{i=1}^n', '06_bigop_limits'),
    (r'\alpha+\beta', '07_greek'),
    (r'\text{hello}', '08_text'),
    (r'\sqrt[3]{x}', '09_nth_root'),
    (r'\sin x', '10_function'),
    // Empty numerator and denominator prove placeholder visuals are painted, not merely recorded as rects.
    (r'\frac{a}{}', '11_empty_slots'),
  ];

  for (final entry in cases) {
    final latex = entry.$1;
    final name = entry.$2;
    testWidgets('paints "$latex"', (tester) async {
      final root = renderToBox(latex);
      final key = ValueKey<String>(name);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: RenderMathEditable(
                root: root,
                style: const MathRenderStyle(fontSize: 48),
              ),
            ),
          ),
        ),
      );

      await expectLater(
        find.byKey(key),
        matchesGoldenFile('goldens/box_painter_$name.png'),
      );
    });
  }
}
