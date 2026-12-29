import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController;
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditableBox;
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

/// Structures the editor can produce, as a single root child so that the
/// caret at offset 0 is "before the structure" and the caret at offset 1 is
/// "after the structure".
const List<(String, String)> _structures = <(String, String)>[
  ('fraction', r'\frac{1}{2}'),
  ('power', r'x^2'),
  ('subscript', r'x_2'),
  ('sub+superscript', r'x_2^3'),
  ('square root', r'\sqrt{x}'),
  ('nth root', r'\sqrt[3]{x}'),
  (r'\left( \right)', r'\left(a\right)'),
  (r'\left[ \right]', r'\left[a\right]'),
  ('pmatrix', r'\begin{pmatrix}a\end{pmatrix}'),
  ('bmatrix', r'\begin{bmatrix}a\end{bmatrix}'),
  ('vmatrix', r'\begin{vmatrix}a\end{vmatrix}'),
  ('cases', r'\begin{cases}a\end{cases}'),
  ('aligned', r'\begin{aligned}a\end{aligned}'),
  ('sum limits', r'\sum_{i=1}^{n}'),
  ('prod limits', r'\prod_{i=1}^{n}'),
  ('integral limits', r'\int_{0}^{1}'),
  ('limit', r'\lim_{x\to0}'),
  ('overline', r'\overline{x}'),
  ('underline', r'\underline{x}'),
  ('accent', r'\hat{x}'),
  ('text', r'\text{abc}'),
  (
    'nested fraction/matrix/root',
    r'\sqrt{\begin{pmatrix}\frac{1}{2}\end{pmatrix}}',
  ),
];

/// Lays out [latex] in the same field and returns its independent width.
Future<double> _laidOutWidth(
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

/// Independent shell edges from two fresh layouts, not the target hit map.
///
/// The sentinel is an open delimiter, so juxtaposing any structure adds no
/// binary/relation spacing or italic correction. Subtracting the truncated
/// prefix's width leaves exactly the shell's laid-out advance, including
/// untagged delimiters, radicals and rules.
Future<(double left, double right)> _contentEdges(
  WidgetTester tester,
  MathEditingController controller,
  RenderMathEditableBox box,
  String latex,
) async {
  final sentinel = await _laidOutWidth(tester, controller, box, '(');
  final withStructure = await _laidOutWidth(tester, controller, box, '($latex');
  return (0.0, withStructure - sentinel);
}

void main() {
  group('tap targets follow the corrected root boundaries', () {
    testWidgets('tapping just right of a trailing matrix lands after it', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'\begin{pmatrix}a\end{pmatrix}',
        width: 1200,
      );
      c.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();
      // The caret now sits at the painted right edge, past the `)` bracket.
      final after = box.hitMap.caretRect(
        MathPosition(offset: c.document.root.length),
      );
      check(
        after.left,
        because: 'box width=${box.size.width}',
      ).isGreaterThan(box.size.width - 1);
      final point = box.localToGlobal(
        Offset(box.size.width + 6, box.size.height / 2),
      );
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 400));
      check(
        c.selection.extent,
        because: '${c.selection}',
      ).equals(MathPosition(offset: c.document.root.length));
    });

    testWidgets(
      'tapping the centre of the corrected trailing caret lands on it',
      (tester) async {
        for (final (name, latex) in _structures) {
          final (c, box) = await pumpCaretField(
            tester,
            latex: latex,
            width: 1200,
          );
          final end = MathPosition(offset: c.document.root.length);
          final rect = box.hitMap.caretRect(end);
          final point = box.localToGlobal(rect.center);
          await tester.tapAt(point);
          await tester.pump(const Duration(milliseconds: 400));
          // Nested slot carets can share the same geometric centre; a tap
          // must land on a caret whose rect centre is the tapped point.
          final landed = box.hitMap.caretRect(c.selection.extent).center;
          check(
            (landed - rect.center).distance,
            because: '$name $latex: tapped=${rect.center} landed=$landed',
          ).isLessThan(1.0);
        }
      },
    );
  });

  for (final (name, latex) in _structures) {
    for (final scale in <double>[1.0, 2.0]) {
      testWidgets('$name @${scale}x: boundary carets hug the painted shell', (
        tester,
      ) async {
        final (c, box) = await pumpCaretField(
          tester,
          latex: latex,
          width: 1200,
          fontSize: 22 * scale,
        );

        // Read the target layout before the independent truth layouts replace
        // it. The truth never reads this hit map's structure extents.
        final endOffset = c.document.root.length;
        final after = box.hitMap
            .caretRect(MathPosition(offset: endOffset))
            .left;
        final before = box.hitMap.caretRect(MathPosition(offset: 0)).left;
        final (truthLeft, truthRight) = await _contentEdges(
          tester,
          c,
          box,
          latex,
        );

        check(
          (after - truthRight).abs(),
          because:
              '$name @${scale}x $latex: caret after=$after '
              'truth right=$truthRight (delta=${after - truthRight})',
        ).isLessThan(1.0);
        check(
          (before - truthLeft).abs(),
          because:
              '$name @${scale}x $latex: caret before=$before '
              'truth left=$truthLeft (delta=${before - truthLeft})',
        ).isLessThan(1.0);
      });
    }
  }

  group('only-child structures stay inside their shell', () {
    const shells = <(String, String, bool)>[
      ('delimiter', r'\left(\frac12\right)', false),
      ('radical', r'\sqrt{\frac12}', true),
    ];
    for (final (name, latex, isRadical) in shells) {
      for (final scale in <double>[1.0, 2.0]) {
        testWidgets('$name @${scale}x: inner start/end are strictly inside', (
          tester,
        ) async {
          final (c, box) = await pumpCaretField(
            tester,
            latex: latex,
            width: 600,
            fontSize: 22 * scale,
          );
          final shell = c.document.root.children.single;
          final inner = shell.slots.single.children.single;
          check(inner, because: latex).isA<FractionNode>();
          final path = <SlotSegment>[SlotSegment(shell.id, 0)];
          final outerBefore = box.hitMap
              .caretRect(MathPosition(offset: 0))
              .left;
          final outerAfter = box.hitMap
              .caretRect(MathPosition(offset: c.document.root.length))
              .left;
          final innerStart = box.hitMap
              .caretRect(MathPosition(slotPath: path, offset: 0))
              .left;
          final innerEnd = box.hitMap
              .caretRect(MathPosition(slotPath: path, offset: 1))
              .left;

          check(
            innerStart,
            because:
                '$name @${scale}x $latex: inner start=$innerStart must be '
                'right of outer before=$outerBefore',
          ).isGreaterThan(outerBefore);
          check(
            innerEnd,
            because:
                '$name @${scale}x $latex: inner end=$innerEnd must be left '
                'of outer after=$outerAfter',
          ).isLessThan(outerAfter);
          check(
            innerStart,
            because:
                '$name @${scale}x $latex: inner start=$innerStart must stay '
                'left of inner end=$innerEnd',
          ).isLessThan(innerEnd);

          if (isRadical) {
            // The radical sign is untagged and precedes the first radicand
            // atom. Starting no earlier than that independently painted atom
            // proves the caret is beyond the sign, not back at the shell edge.
            final radicandInkLeft = box.hitMap.hitBoxes
                .where(
                  (hit) =>
                      hit.position.slotPath.isNotEmpty &&
                      hit.position.slotPath.first.nodeId == shell.id,
                )
                .map((hit) => hit.rect.left)
                .reduce((a, b) => a < b ? a : b);
            check(
              innerStart + 1.0,
              because:
                  '$name @${scale}x $latex: radicand start=$innerStart must '
                  'be after the root sign (first radicand ink='
                  '$radicandInkLeft)',
            ).isGreaterThan(radicandInkLeft);
          }
        });
      }
    }
  });
}
