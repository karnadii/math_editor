/// Key grid uniformity tests.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart' show key, keyBox, pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart';

void main() {
  setUpAll(loadKeyboardFonts);

  group('PART B – flex sum uniformity', () {
    test('(1) for every tab asserts all rows have equal flex sums', () {
      for (final tab in redesignedStandardLayout.tabs) {
        check(tab.rows, because: '${tab.id} rows').isNotEmpty;
        final firstRowSum = tab.rows.first.fold<double>(
          0.0,
          (sum, k) => sum + k.flex,
        );
        for (var r = 1; r < tab.rows.length; r++) {
          final rowSum = tab.rows[r].fold<double>(
            0.0,
            (sum, k) => sum + k.flex,
          );
          check(
            rowSum,
            because:
                'tab ${tab.id} row $r flex sum ($rowSum) == row 0 ($firstRowSum)',
          ).isCloseTo(firstRowSum, 1e-9);
        }
      }
    });

    for (final size in const <Size>[Size(360, 640), Size(760, 700)]) {
      testWidgets(
        '(2) at ${size.width.toInt()}x${size.height.toInt()} all flex==1 keys have equal rendered widths and f(x) cluster gaps align',
        (tester) async {
          for (final tabConfig in redesignedStandardLayout.tabs) {
            resetSurface(tester);
            await pumpRedesign(tester, size: size, textScale: 1.0);
            final tabId = tabConfig.id!;
            if (tabId != '123') {
              await showPage(tester, tabId, settles: false);
              await tester.pump();
            }

            // (2a) all flex == 1 keys in this tab have equal rendered widths (tolerance 0.5 dp)
            final flex1Keys = <MathKeyConfig>[];
            for (final row in tabConfig.rows) {
              for (final k in row) {
                if (k.behavior != MathKeyBehavior.gap && k.flex == 1.0) {
                  flex1Keys.add(k);
                }
              }
            }

            check(flex1Keys, because: '$tabId flex==1 keys').isNotEmpty;
            final firstKeyBox = keyBox(key('$tabId.${flex1Keys.first.id}'))
                .first;
            final expectedWidth = tester.getSize(firstKeyBox).width;

            for (final k in flex1Keys) {
              final box = keyBox(key('$tabId.${k.id}')).first;
              final width = tester.getSize(box).width;
              check(
                width,
                because:
                    'key $tabId.${k.id} rendered width ($width) vs expected ($expectedWidth) at ${size.width.toInt()}x${size.height.toInt()}',
              ).isCloseTo(expectedWidth, 0.5);
            }

            // (2b) for f(x), cluster gap x positions coincide across rows
            if (tabConfig.id == 'fx') {
              const gap1LeftKeys = ['fx.tan', 'fx.arctan', 'fx.exp', 'fx.text'];
              const gap1RightKeys = [
                'fx.sum',
                'fx.limit',
                'fx.partial',
                'fx.lparen',
              ];
              const gap2LeftKeys = [
                'fx.product',
                'fx.infinity',
                'fx.command',
                'fx.tab',
              ];
              const gap2RightKeys = [
                'fx.pmatrix',
                'fx.floor',
                'fx.up',
                'fx.left',
              ];

              final expectedGap1Left = tester
                  .getRect(key(gap1LeftKeys.first))
                  .right;
              final expectedGap1Right = tester
                  .getRect(key(gap1RightKeys.first))
                  .left;
              final expectedGap2Left = tester
                  .getRect(key(gap2LeftKeys.first))
                  .right;
              final expectedGap2Right = tester
                  .getRect(key(gap2RightKeys.first))
                  .left;

              for (var r = 0; r < 4; r++) {
                final g1Left = tester.getRect(key(gap1LeftKeys[r])).right;
                final g1Right = tester.getRect(key(gap1RightKeys[r])).left;
                final g2Left = tester.getRect(key(gap2LeftKeys[r])).right;
                final g2Right = tester.getRect(key(gap2RightKeys[r])).left;

                check(
                  g1Left,
                  because:
                      'row $r gap 1 left edge ($g1Left) matches row 0 ($expectedGap1Left)',
                ).isCloseTo(expectedGap1Left, 0.5);
                check(
                  g1Right,
                  because:
                      'row $r gap 1 right edge ($g1Right) matches row 0 ($expectedGap1Right)',
                ).isCloseTo(expectedGap1Right, 0.5);
                check(
                  g2Left,
                  because:
                      'row $r gap 2 left edge ($g2Left) matches row 0 ($expectedGap2Left)',
                ).isCloseTo(expectedGap2Left, 0.5);
                check(
                  g2Right,
                  because:
                      'row $r gap 2 right edge ($g2Right) matches row 0 ($expectedGap2Right)',
                ).isCloseTo(expectedGap2Right, 0.5);
              }
            }
          }
        },
      );
    }
  });
}
