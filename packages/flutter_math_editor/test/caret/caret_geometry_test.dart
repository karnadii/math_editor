/// Caret rect geometry.
///
/// Each assertion states the expected geometry. Before, they failed:
/// a caret after a structure fell back to the x=0 root rect (R), the x could
/// move backwards (M), and the height collapsed to the preceding glyph's box
/// (H).
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

void main() {
  group('R. caret rect after a trailing or adjacent structure', () {
    for (final (name, typed) in <(String, String)>[
      ('power x^2 then Right', 'x^2>'),
      ('fraction 1/2 then Right', '1/2>'),
      ('delimiter (a) via closer', '(a)'),
    ]) {
      testWidgets('$name: caret is painted at the content end', (tester) async {
        final (c, box) = await pumpCaretField(tester);
        await pressKeys(tester, typed);
        check(c.selection.extent.slotPath, because: c.latex).isEmpty;
        final rect = caretAt(c, box);
        check(
          rect.left,
          because:
              '${c.latex}: caret x=${rect.left}, '
              'content right=${contentRight(box)}, '
              'rootCaretRect=${box.hitMap.rootCaretRect}',
        ).isGreaterThan(contentRight(box) - 2);
      });
    }

    testWidgets('sqrt then initial caret: caret at the content end', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester, latex: r'\sqrt{x}');
      final rect = caretAt(c, box);
      check(
        rect.left,
        because: 'x=${rect.left}',
      ).isGreaterThan(contentRight(box) - 2);
    });

    testWidgets('caret between two adjacent fractions is not at x=0', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'1+\frac{a}{b}\frac{c}{d}',
      );
      c.selection = MathSelection.collapsed(MathPosition(offset: 3));
      await tester.pump();
      check(caretAt(c, box).left).isGreaterThan(20);
    });
  });

  group('M. caret x is monotonic along the root slot (property)', () {
    testWidgets('random hardware typing, then every root offset', (
      tester,
    ) async {
      const alphabet = '12xy+-=/^()>>';
      final failures = <String>[];
      for (var seed = 0; seed < 15; seed++) {
        final rnd = Random(seed);
        final seq = List.generate(
          25,
          (_) => alphabet[rnd.nextInt(alphabet.length)],
        ).join();
        final (c, box) = await pumpCaretField(tester);
        await pressKeys(tester, seq);
        final root = c.document.root;
        var last = -1.0;
        for (var k = 0; k <= root.length; k++) {
          final x = box.hitMap.caretRect(MathPosition(offset: k)).left;
          if (x + 0.5 < last) {
            failures.add('seed=$seed seq=$seq ${c.latex} @root$k x=$x < $last');
            break;
          }
          last = x;
        }
      }
      check(failures, because: failures.join('\n')).isEmpty;
    });
  });

  group('H. caret height consistency', () {
    testWidgets('caret height does not collapse after `.` or `-`', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester, latex: r'1.5-x');
      final heights = <double>[
        for (var k = 0; k <= c.document.root.length; k++)
          box.hitMap.caretRect(MathPosition(offset: k)).height,
      ];
      final ratio = heights.reduce(min) / heights.reduce(max);
      check(ratio, because: 'heights=$heights').isGreaterThan(0.6);
    });
  });
}
