import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/vertical_navigation.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  group('verticalCandidates', () {
    test('a fraction numerator looks down into the denominator', () {
      final from = MathPosition(slotPath: <SlotSegment>[fNum], offset: 0);

      // At the numerator's top edge we now bubble outward to the
      // script above the fraction instead of returning nothing.
      check(verticalCandidates(nestedDocument, from, up: true)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[sSup], offset: 0),
        ],
      );
      check(verticalCandidates(nestedDocument, from, up: false)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[fDen], offset: 0),
          MathPosition(slotPath: <SlotSegment>[fDen], offset: 1),
        ],
      );
    });

    test('a fraction denominator looks up into the numerator', () {
      final from = MathPosition(slotPath: <SlotSegment>[fDen], offset: 0);

      check(verticalCandidates(nestedDocument, from, up: true)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[fNum], offset: 0),
          MathPosition(slotPath: <SlotSegment>[fNum], offset: 1),
        ],
      );
      // Bubble outward to the script below the fraction.
      check(verticalCandidates(nestedDocument, from, up: false)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[sSub], offset: 0),
          MathPosition(slotPath: <SlotSegment>[sSub], offset: 1),
        ],
      );
    });

    test('a script offers the base row and the other script row', () {
      final superscript = MathPosition(
        slotPath: <SlotSegment>[sSup],
        offset: 0,
      );
      final subscript = MathPosition(slotPath: <SlotSegment>[sSub], offset: 0);

      check(
        verticalCandidates(nestedDocument, superscript, up: false),
      ).deepEquals(<MathPosition>[
        MathPosition(offset: 2),
        MathPosition(slotPath: <SlotSegment>[sSub], offset: 0),
        MathPosition(slotPath: <SlotSegment>[sSub], offset: 1),
      ]);
      check(verticalCandidates(nestedDocument, subscript, up: true)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[sSup], offset: 0),
          MathPosition(offset: 2),
        ],
      );
    });

    test('a big operator offers the base row and the other limit', () {
      final upper = MathPosition(slotPath: <SlotSegment>[bigUpper], offset: 0);
      final lower = MathPosition(slotPath: <SlotSegment>[bigLower], offset: 0);

      check(verticalCandidates(nestedDocument, upper, up: false)).deepEquals(
        <MathPosition>[
          MathPosition(offset: 3),
          MathPosition(slotPath: <SlotSegment>[bigLower], offset: 0),
        ],
      );
      check(verticalCandidates(nestedDocument, lower, up: true)).deepEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[bigUpper], offset: 0),
          MathPosition(offset: 3),
        ],
      );
    });

    test('a caret in a parent slot considers adjacent stacked nodes', () {
      final from = MathPosition(offset: 2);

      check(verticalCandidates(nestedDocument, from, up: true)).unorderedEquals(
        <MathPosition>[
          MathPosition(slotPath: <SlotSegment>[fNum], offset: 0),
          MathPosition(slotPath: <SlotSegment>[fNum], offset: 1),
          MathPosition(slotPath: <SlotSegment>[sSup], offset: 0),
        ],
      );
      check(
        verticalCandidates(nestedDocument, from, up: false),
      ).unorderedEquals(<MathPosition>[
        MathPosition(slotPath: <SlotSegment>[fDen], offset: 0),
        MathPosition(slotPath: <SlotSegment>[fDen], offset: 1),
        MathPosition(slotPath: <SlotSegment>[sSub], offset: 0),
        MathPosition(slotPath: <SlotSegment>[sSub], offset: 1),
      ]);
    });

    test('a caret with no stacked neighbour yields no candidates', () {
      final from = MathPosition(offset: 0);
      check(verticalCandidates(nestedDocument, from, up: true)).isEmpty;
      check(verticalCandidates(nestedDocument, from, up: false)).isEmpty;
    });

    test('a matrix cell offers the same column of the row above and below', () {
      final document = mathDocumentFromLatex(
        r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      final matrix = document.root.children.single as MatrixNode;
      final from = MathPosition(
        slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
        offset: 1,
      );
      check(verticalCandidates(document, from, up: true)).isEmpty;
      check(verticalCandidates(document, from, up: false)).deepEquals(
        <MathPosition>[
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 2)],
            offset: 0,
          ),
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 2)],
            offset: 1,
          ),
        ],
      );

      final bottom = MathPosition(
        slotPath: <SlotSegment>[SlotSegment(matrix.id, 2)],
        offset: 0,
      );
      check(verticalCandidates(document, bottom, up: true)).deepEquals(
        <MathPosition>[
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 0,
          ),
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 1,
          ),
        ],
      );
    });

    test('a matrix row change clamps the column into a ragged row', () {
      final document = mathDocumentFromLatex(
        r'\begin{matrix}a&b&c\\d\end{matrix}',
      );
      final matrix = document.root.children.single as MatrixNode;
      // Cell 2 is row 0, column 2; row 1 has a single cell (index 3).
      final from = MathPosition(
        slotPath: <SlotSegment>[SlotSegment(matrix.id, 2)],
        offset: 0,
      );
      check(verticalCandidates(document, from, up: false)).deepEquals(
        <MathPosition>[
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 3)],
            offset: 0,
          ),
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 3)],
            offset: 1,
          ),
        ],
      );
    });

    test('a raw LaTeX matrix stays a single atom with no cell candidates', () {
      final matrix = MathDocument(
        root: MathSlot([
          RawLatexNode(id: 'm', latex: r'\begin{matrix}a\end{matrix}'),
        ]),
      );
      final from = MathPosition(offset: 1);
      check(verticalCandidates(matrix, from, up: true)).isEmpty;
      check(verticalCandidates(matrix, from, up: false)).isEmpty;
    });
  });
}
