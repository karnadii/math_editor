import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show MathKeyboardMetrics;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/keyboard_pages.dart' show layoutWithTabs;

/// Port. Tab labels are `Text` widgets and `Text` already applies the
/// ambient `TextScaler`; the header also multiplies the *declared* size
/// by the width scale `sf` only. Multiplying by the text
/// scale in code too would scale the label twice and clip it.
Widget _keyboard(double scale) => MediaQuery(
  data: MediaQueryData(
    size: const Size(1200, 1600),
    textScaler: TextScaler.linear(scale),
  ),
  child: MaterialApp(
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 480,
          child: MathKeyboard(
            controller: MathEditingController(),
            layout: layoutWithTabs,
          ),
        ),
      ),
    ),
  ),
);

void main() {
  for (final scale in <double>[1, 2]) {
    testWidgets('tab labels are scaled exactly once at ${scale}x', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1200, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(_keyboard(scale));

      final sf = MathKeyboardMetrics.sf(
        keyAreaWidth: MathKeyboardMetrics.maxWidth,
        viewportHeight: 1600,
        textScale: scale,
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byKey(const ValueKey<String>('math-tab-123')),
          matching: find.byType(RichText),
        ),
      );
      final declared = paragraph.text.style?.fontSize;
      check(
        declared!,
        because: 'declared font size is 14 x sf, never x the text scale',
      ).isCloseTo(MathKeyboardMetrics.tabLabelSize * sf, 0.01);
      check(
        paragraph.textScaler.scale(declared),
        because: 'effective font size is 14 x sf x the ambient text scale',
      ).isCloseTo(MathKeyboardMetrics.tabLabelSize * sf * scale, 0.01);
      // The label must fit inside the header (44 x g x sf), not the old 28 px
      // tab bar.
      check(
        tester
            .getSize(find.byKey(const ValueKey<String>('math-tab-123')))
            .height,
      ).isGreaterOrEqual(paragraph.size.height);
    });
  }
}
