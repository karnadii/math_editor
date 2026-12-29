/// Header tab labels inherit the theme's font family and paint
/// glyph-shaped ink, not Ahem's solid bars (the yellow-underline fix must not
/// turn the tabs into rectangles).
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show pumpRedesign, resetSurface, tab;
import 'support/ink_bounds.dart' show captureInkProbe;
import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart' show layoutWithTabs;

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('tab labels inherit a font and are not solid bars', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);

    final finder = find.descendant(of: tab('123'), matching: find.byType(Text));
    final widget = tester.widget<Text>(finder.first);
    final element = tester.element(finder.first);
    final effective = DefaultTextStyle.of(element).style
        .merge(widget.style ?? const TextStyle());
    check(
      effective.fontFamily,
      because:
          'tab label font family ${effective.fontFamily} follows '
          'Theme.of(context)',
    ).isNotNull;
    check(
      effective.fontSize,
      because: 'declared tab size ${effective.fontSize}',
    ).equals(14);
    check(
      effective.fontWeight,
      because: 'declared tab weight ${effective.fontWeight}',
    ).equals(FontWeight.w600);

    // Line-box height of the same text, used as the "solid bar" reference.
    final painter = TextPainter(
      text: TextSpan(text: '123', style: effective),
      textDirection: TextDirection.ltr,
    )..layout();
    final lineBox = painter.height;
    final probe = await captureInkProbe(
      tester,
      size: const Size(80, 40),
      fill: const Color(0xFFFFFFFF),
      child: Text('123', style: effective),
    );
    check(
      probe.box.height,
      because:
          'ink height ${probe.box.height} < 0.8 x line box $lineBox '
          '(a solid Ahem bar fills the line box)',
    ).isLessThan(lineBox * 0.8);
    check(
      probe.columnRuns,
      because: '"123" has separate glyph columns, a bar has one: $probe',
    ).isGreaterOrEqual(3);
  });
}
