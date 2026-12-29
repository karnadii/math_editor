/// Navigation keys must not look like typed characters.
///
/// The four arrow keys (left, right, up, down) render with matching Material
/// arrow icons (arrow_back, arrow_forward, arrow_upward, arrow_downward).
/// They must be clearly different from the `<` and `>` relation keys and the
/// power key. Semantics labels remain unchanged.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keycap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'redesign_support.dart' show key, pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;

void main() {
  setUpAll(loadKeyboardFonts);

  group('navigation keys icon rendering', () {
    testWidgets('four nav keys render matching arrow icons, not text', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester);

      // Check the 4 navigation keys on the 123 tab.
      for (final (id, expectedIcon, expectedLabel)
          in <(String, IconData, String)>[
            ('123.left', Icons.arrow_back, 'Left arrow'),
            ('123.right', Icons.arrow_forward, 'Right arrow'),
            ('123.up', Icons.arrow_upward, 'Up arrow'),
            ('123.down', Icons.arrow_downward, 'Down arrow'),
          ]) {
        final keyFinder = key(id);
        expect(keyFinder, findsOneWidget);

        // Must render an Icon widget with the expected Material arrow icon.
        final iconFinder = find.descendant(
          of: keyFinder,
          matching: find.byType(Icon),
        );
        expect(
          iconFinder,
          findsOneWidget,
          reason: '$id must render an Icon widget',
        );
        final icon = tester.widget<Icon>(iconFinder);
        check(icon.icon, because: '$id IconData').equals(expectedIcon);

        // Must NOT render any Text widget for its label.
        final textFinder = find.descendant(
          of: keyFinder,
          matching: find.byType(Text),
        );
        expect(
          textFinder,
          findsNothing,
          reason: '$id must not render a Text widget',
        );

        // Semantics label must remain unchanged.
        final semanticsFinder = find.descendant(
          of: keyFinder,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == expectedLabel,
          ),
        );
        expect(
          semanticsFinder,
          findsOneWidget,
          reason: '$id semantics label must be "$expectedLabel"',
        );
      }
    });

    testWidgets('the relation key renders text, not an icon', (tester) async {
      resetSurface(tester);
      await pumpRedesign(tester);

      for (final (id, expectedChar, expectedLabel)
          in <(String, String, String)>[('123.equals', '=', 'Equals')]) {
        final keyFinder = key(id);
        expect(keyFinder, findsOneWidget);

        // Must render a Text widget.
        final textFinder = find.descendant(
          of: keyFinder,
          matching: find.text(expectedChar),
        );
        expect(
          textFinder,
          findsOneWidget,
          reason: '$id must render Text("$expectedChar")',
        );

        // Must NOT render an Icon.
        final iconFinder = find.descendant(
          of: keyFinder,
          matching: find.byType(Icon),
        );
        expect(iconFinder, findsNothing, reason: '$id must not render an Icon');

        // Semantics label must remain unchanged.
        final semanticsFinder = find.descendant(
          of: keyFinder,
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.label == expectedLabel,
          ),
        );
        expect(
          semanticsFinder,
          findsOneWidget,
          reason: '$id semantics label must be "$expectedLabel"',
        );
      }
    });

    testWidgets('power key renders KaTeX structure, not an arrow icon', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester);

      final powerKey = key('123.power');
      expect(powerKey, findsOneWidget);

      final keycap = find.descendant(
        of: powerKey,
        matching: find.byType(MathKeycap),
      );
      expect(
        keycap,
        findsOneWidget,
        reason: 'power key must render MathKeycap',
      );

      final iconFinder = find.descendant(
        of: powerKey,
        matching: find.byType(Icon),
      );
      expect(
        iconFinder,
        findsNothing,
        reason: 'power key must not render an Icon',
      );
    });
  });
}
