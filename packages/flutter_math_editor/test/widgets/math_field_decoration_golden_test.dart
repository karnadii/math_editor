@Tags(['golden'])
library;

import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Linux-only goldens proving a fully decorated `MathField` paints correctly
/// in light and dark themes.
void main() {
  const fieldKey = ValueKey<String>('decorated_field');

  Widget decoratedField(ThemeData theme) => MaterialApp(
    theme: theme,
    home: Scaffold(
      body: Center(
        child: RepaintBoundary(
          key: fieldKey,
          child: ColoredBox(
            color: theme.colorScheme.surface,
            child: SizedBox(
              width: 360,
              height: 180,
              child: MathField(
                decoration: const InputDecoration(
                  labelText: 'Expression',
                  hintText: 'Type a formula',
                  helperText: 'LaTeX supported',
                  prefixText: 'f=',
                  border: OutlineInputBorder(),
                ),
                style: const MathFieldStyle(fontSize: 24),
                keyboardType: MathKeyboardType.system,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('light decorated field', (tester) async {
    await tester.pumpWidget(decoratedField(ThemeData.light()));
    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/decoration_light.png'),
    );
  });

  testWidgets('dark decorated field', (tester) async {
    await tester.pumpWidget(decoratedField(ThemeData.dark()));
    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/decoration_dark.png'),
    );
  });

  testWidgets('dark decorated field with an error', (tester) async {
    final theme = ThemeData.dark();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: fieldKey,
              child: ColoredBox(
                color: theme.colorScheme.surface,
                child: SizedBox(
                  width: 360,
                  height: 180,
                  child: MathField(
                    decoration: const InputDecoration(
                      labelText: 'Expression',
                      errorText: 'Required field',
                      border: OutlineInputBorder(),
                    ),
                    style: const MathFieldStyle(fontSize: 24),
                    keyboardType: MathKeyboardType.system,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byKey(fieldKey),
      matchesGoldenFile('goldens/decoration_dark_error.png'),
    );
  });
}
