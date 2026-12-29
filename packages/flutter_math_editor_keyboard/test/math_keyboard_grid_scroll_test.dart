/// Spurious 1 dp grid scroll and short-viewport scroll tests.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart' show showPage;

void main() {
  setUpAll(loadKeyboardFonts);

  const heights = <double>[
    500,
    550,
    600,
    650,
    700,
    750,
    800,
    850,
    900,
    950,
    1000,
  ];
  const widths = <double>[360, 400, 760, 1024];
  const textScales = <double>[1.0, 1.5];
  const tabIds = <String>['123', 'fx', 'abc', 'greek'];

  testWidgets(
    'grid scroll extent is < 0.5 whenever cap is not binding across sweep',
    (tester) async {
      final scrollableFinder = find.descendant(
        of: find.byKey(const Key('math-redesign-grid-capped')),
        matching: find.byType(Scrollable),
      );

      for (final w in widths) {
        for (final t in textScales) {
          for (final h in heights) {
            resetSurface(tester);
            await pumpRedesign(tester, size: Size(w, h), textScale: t);

            // Independent of `sf`: the keyboard fits without scrolling
            // whenever the cap admits its natural height at sf == 1 plus the
            // header divider. (Deriving this from `sf` made the guard
            // tautological: the old formula was classed as "binding".)
            final naturalWithDivider =
                MathKeyboardMetrics.naturalHeight(
                  MathKeyboardMetrics.defaultRows,
                  textScale: t,
                ) +
                MathKeyboardMetrics.headerDividerWidth;
            final cap = MathKeyboardMetrics.heightCap(h, t);
            final capNotBinding = naturalWithDivider <= cap;

            for (final tabId in tabIds) {
              if (tabId != '123') {
                await showPage(tester, tabId, settles: false);
                await tester.pump();
              }

              if (capNotBinding) {
                final scrollPosition = tester
                    .state<ScrollableState>(scrollableFinder)
                    .position;
                check(
                  scrollPosition.maxScrollExtent,
                  because:
                      'tab $tabId at ${w}x$h (textScale $t) '
                      'maxScrollExtent when natural ($naturalWithDivider) <= cap ($cap)',
                ).isLessThan(0.5);
              }
            }
          }
        }
      }
    },
  );

  testWidgets('short viewport (< 480 dp) caps at short-viewport rule', (
    tester,
  ) async {
    for (final h in <double>[300, 360, 400, 470]) {
      for (final t in <double>[1.0, 1.5]) {
        resetSurface(tester);
        await pumpRedesign(tester, size: Size(360, h), textScale: t);
        final rootHeight = tester
            .getSize(find.byKey(const Key('math-redesign-root')))
            .height;
        final expectedCap = MathKeyboardMetrics.heightCap(h, t);
        check(
          rootHeight,
          because: 'height $h textScale $t respects short viewport cap',
        ).isCloseTo(expectedCap, 0.5);
        check(
          expectedCap,
          because: 'cap keeps header, pinned tail and one row visible',
        ).isGreaterOrEqual(
          MathKeyboardMetrics.compactMinimumHeight(h, textScale: t) - 0.01,
        );
      }
    }
  });
}
