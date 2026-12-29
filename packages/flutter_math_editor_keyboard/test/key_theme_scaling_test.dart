/// The engine scales a per-key theme once, by the keyboard's scale factor.
///
/// `LayeredKeyboardKey.theme` used to be used as given, so the widget
/// pre-scaled it. Since flutter_layered_keyboard 0.2 the engine scales it
/// itself; these guards fail if the local pre-scaling comes back and the key
/// spacing, elevation or visible key height is scaled twice.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show FlatKeycap, LayeredKeyboardKey;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart'
    show key, keyBox, pumpRedesign, resetSurface, visibleKeyHeight;
import 'support/test_fonts.dart' show loadKeyboardFonts;

/// The per-key theme handed to the engine for one key, before its scaling.
LayeredKeyboardKey _keyWidget(WidgetTester tester, String id) => tester.widget(
  find.descendant(of: key(id), matching: find.byType(LayeredKeyboardKey)),
);

BoxDecoration _keyDecoration(WidgetTester tester, String id) =>
    tester.widget<AnimatedContainer>(keyBox(key(id)).first).decoration!
        as BoxDecoration;

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('role theme stays at scale 1 for the engine to scale once', (
    tester,
  ) async {
    for (final width in <double>[360, 1024]) {
      resetSurface(tester);
      await pumpRedesign(tester, size: Size(width, width == 360 ? 640 : 768));
      final theme = _keyWidget(tester, '123.digit-7').theme!;
      check(
        theme.keySpacing,
        because: 'base key spacing at width $width',
      ).isCloseTo(MathKeyboardMetrics.baseKeyGap, 0.001);
      check(
        (theme.keycap as FlatKeycap).elevation,
        because: 'base elevation at width $width',
      ).isCloseTo(MathKeyboardMetrics.lightElevation, 0.001);
    }
  });

  testWidgets('key gap and elevation scale exactly once at sf 1.2', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(1024, 768));
    final sf = MathKeyboardMetrics.sf(keyAreaWidth: 720, viewportHeight: 768);
    check(
      sf,
      because: '1024 dp key area uses the 1.2 cap',
    ).isCloseTo(1.2, 1e-9);

    final seven = tester.getRect(keyBox(key('123.digit-7')).first);
    final eight = tester.getRect(keyBox(key('123.digit-8')).first);
    check(
      eight.left - seven.right,
      because: 'horizontal key gap is 6 dp times sf, not sf squared',
    ).isCloseTo(MathKeyboardMetrics.baseKeyGap * sf, 0.01);

    check(
      visibleKeyHeight(tester, '123.digit-7'),
      because: 'visible key height at sf 1.2',
    ).isCloseTo(
      MathKeyboardMetrics.rowPitch(sf: sf) - MathKeyboardMetrics.keyGap(sf: sf),
      0.01,
    );

    final shadow = _keyDecoration(tester, '123.digit-7').boxShadow!.single;
    // The engine paints the lip shadow at `keyElevation * scaleFactor`, and
    // the theme it reads is already scaled once, so the rendered offset is
    // sf squared. A theme we pre-scaled would render sf cubed (1.728).
    check(
      shadow.offset.dy,
      because: 'elevation offset from an unscaled theme, not a pre-scaled one',
    ).isCloseTo(MathKeyboardMetrics.lightElevation * sf * sf, 0.01);
    check(
      shadow.blurRadius,
      because: 'elevation blur scales once',
    ).isCloseTo(0.5 * sf, 0.01);
  });
}
