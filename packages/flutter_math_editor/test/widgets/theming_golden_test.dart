@Tags(['golden'])
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

/// Linux-only goldens proving that a `MathField` honours light and dark
/// themes and still lays out at 200% text scale.
void main() {
  const fieldKey = ValueKey<String>('themed_field');

  Widget themedField({required ThemeData theme, TextScaler? textScaler}) {
    Widget app = MaterialApp(
      theme: theme,
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(
            key: fieldKey,
            child: ColoredBox(
              color: theme.colorScheme.surface,
              child: SizedBox(
                width: 360,
                height: 160,
                child: MathField(
                  controller: MathEditingController(
                    initialLatex: r'\frac{a}{b}+c',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (textScaler != null) {
      app = MediaQuery(
        data: MediaQueryData(textScaler: textScaler),
        child: app,
      );
    }
    return app;
  }

  RenderMathEditableBox box(WidgetTester tester) => tester
      .renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

  testWidgets('light theme field', (tester) async {
    await tester.pumpWidget(themedField(theme: ThemeData.light()));
    check(box(tester).size.width).isGreaterThan(0);

    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/theming_light.png'),
    );
  });

  testWidgets('dark theme field', (tester) async {
    await tester.pumpWidget(themedField(theme: ThemeData.dark()));
    check(box(tester).size.width).isGreaterThan(0);

    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/theming_dark.png'),
    );
  });

  testWidgets('200% text scale field', (tester) async {
    await tester.pumpWidget(
      themedField(theme: ThemeData.light(), textScaler: TextScaler.linear(2)),
    );
    final scaled = box(tester).size;
    check(scaled.width).isGreaterThan(0);
    check(scaled.height).isGreaterThan(0);

    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/theming_text_scale_200.png'),
    );
  });

  testWidgets('200% text scale enlarges the formula layout', (tester) async {
    await tester.pumpWidget(themedField(theme: ThemeData.light()));
    final normal = box(tester).size;

    await tester.pumpWidget(
      themedField(theme: ThemeData.light(), textScaler: TextScaler.linear(2)),
    );
    final scaled = box(tester).size;

    check(scaled.width).isGreaterThan(normal.width);
    check(scaled.height).isGreaterThan(normal.height);
  });
}
