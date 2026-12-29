import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditableBox;
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

const int _seed = 20261123;
const int _documents = 120;

const List<String> _atoms = <String>['x', 'y', 'a', '1', '+'];
const List<String> _structures = <String>[
  r'\left(a\right)',
  r'\left[b\right]',
  r'\begin{pmatrix}a\end{pmatrix}',
  r'\begin{bmatrix}b\end{bmatrix}',
  r'\sum_{i=1}^n',
  r'\frac{a}{b}',
];

/// Width of [latex] in [box]'s field.
Future<double> _width(
  WidgetTester tester,
  MathEditingController controller,
  RenderMathEditableBox box,
  String latex,
) async {
  controller.latex = latex;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  return box.size.width;
}

void main() {
  for (final scale in <double>[1.0, 2.0]) {
    testWidgets('seeded random documents keep structure extents ordered '
        'at ${scale}x', (tester) async {
      final random = Random(_seed);
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'x+\left(a\right)+y',
        fontSize: 22 * scale,
        width: 1600,
      );
      var checked = 0;
      for (var i = 0; i < _documents; i++) {
        final tokens = <String>[
          for (var j = 0; j < 3 + random.nextInt(4); j++)
            random.nextBool()
                ? _atoms[random.nextInt(_atoms.length)]
                : _structures[random.nextInt(_structures.length)],
        ];
        // Guarantee a structure with a following sibling.
        if (tokens.length == 3 ||
            !tokens.any((t) => t.startsWith('\\') || t.contains('\\'))) {
          tokens.insert(1, _structures[random.nextInt(_structures.length)]);
          tokens.add('y');
        }
        final latex = tokens.join('+');
        c.latex = latex;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        final document = c.document;
        // Read the full layout's geometry before any truncation changes it.
        final cases =
            <({int index, double caret, double nextLeft, String truth})>[];
        for (var k = 0; k + 1 < document.root.children.length; k++) {
          final child = document.root.children[k];
          // Only shell-carrying structures are under test here.
          if (child.slots.isEmpty) continue;
          final after = MathPosition(offset: k + 1);
          final truncated = MathDocument(
            root: MathSlot(document.root.children.sublist(0, k + 1)),
          );
          cases.add((
            index: k,
            caret: box.hitMap.caretRect(after).left,
            nextLeft: box.hitMap.hitBoxes
                .where((hit) => hit.position == after)
                .map((hit) => hit.rect.left)
                .fold<double>(double.infinity, (a, b) => a < b ? a : b),
            truth: truncated.toLatex(),
          ));
        }
        for (final entry in cases) {
          final truth = await _width(tester, c, box, entry.truth);
          checked++;
          final ok =
              (entry.caret - truth).abs() < 1.0 &&
              (entry.nextLeft == double.infinity ||
                  entry.caret <= entry.nextLeft + 1.0);
          check(
            ok,
            because:
                'seed=$_seed doc=$i scale=${scale}x $latex structure at '
                '${entry.index}: caret=${entry.caret} truth=$truth '
                'nextLeft=${entry.nextLeft}',
          ).isTrue;
        }
      }
      check(
        checked,
        because: 'structures checked at ${scale}x',
      ).isGreaterThan(100);
    });
  }

  group('taps follow corrected middle-structure extents', () {
    testWidgets('tapping just right of a middle matrix lands after it', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'x+\begin{pmatrix}a\end{pmatrix}+y',
        width: 1200,
      );
      final document = c.document;
      final matrix = document.root.children.whereType<MatrixNode>().first;
      final index = document.root.children.indexOf(matrix);
      final after = MathPosition(offset: index + 1);
      final rect = box.hitMap.caretRect(after);
      // Tap on the caret itself, then 3 px to its right (inside the gap
      // before the following `+`, but well past the closing bracket).
      for (final dx in <double>[0.0, 3.0]) {
        final point = box.localToGlobal(Offset(rect.left + dx, rect.center.dy));
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 300));
        check(
          c.selection.extent,
          because: 'tap at dx=$dx, caret x=${rect.left}',
        ).equals(after);
      }
    });
  });
}
