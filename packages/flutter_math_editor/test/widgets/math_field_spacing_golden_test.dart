@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/test_fonts.dart';

/// Real-font regression for the playground's Sample layout. Ahem makes the
/// hint wrap and cannot prove that the visible label-to-formula and
/// formula-to-bottom gaps match.
void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('the sample formula keeps balanced outline label gaps', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(368, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const fieldKey = ValueKey<String>('sample_field');
    final theme = ThemeData(
      useMaterial3: true,
      fontFamily: 'Roboto',
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: RepaintBoundary(
                key: fieldKey,
                child: ColoredBox(
                  color: theme.colorScheme.surface,
                  // The floating label paints above the auto-height field.
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: MathField(
                      controller: MathEditingController(
                        initialLatex:
                            r'\left(\left(4.2 - \left(\frac{\cos\left(x\right)}'
                            r'{\left(\left(x^3\right) - \sin\left(x\right)\right)}'
                            r'\right)\right) + e^{\left(4^2\right)}\right)',
                      ),
                      decoration: InputDecoration(
                        labelText: 'Expression math field',
                        hintText: 'Enter a math expression',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        filled: true,
                      ),
                      keyboardType: MathKeyboardType.system,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final field = tester.getRect(find.byType(MathField));
    final formula = tester.getRect(find.byType(RenderMathEditable));
    final label = tester.getRect(find.text('Expression math field'));
    check(field.width).equals(336);
    check(field.height).isGreaterThan(70);
    check(formula.top - label.bottom)
        .isCloseTo(field.bottom - formula.bottom, 1);

    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/math_field_spacing.png'),
    );
  });
}
