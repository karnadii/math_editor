import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditableBox;
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

/// A shell-carrying structure: name, LaTeX, and the AST node kind to locate.
typedef _Structure = ({
  String name,
  String latex,
  bool Function(MathNode) isNode,
});

bool _isDelimiter(MathNode n) => n is DelimiterNode;
bool _isMatrix(MathNode n) => n is MatrixNode;
bool _isBigOp(MathNode n) => n is BigOpNode;

final List<_Structure> _structures = <_Structure>[
  (name: 'left-paren', latex: r'\left(a\right)', isNode: _isDelimiter),
  (name: 'left-bracket', latex: r'\left[a\right]', isNode: _isDelimiter),
  (name: 'pmatrix', latex: r'\begin{pmatrix}a\end{pmatrix}', isNode: _isMatrix),
  (name: 'bmatrix', latex: r'\begin{bmatrix}a\end{bmatrix}', isNode: _isMatrix),
  (name: 'vmatrix', latex: r'\begin{vmatrix}a\end{vmatrix}', isNode: _isMatrix),
  (name: 'cases', latex: r'\begin{cases}a\end{cases}', isNode: _isMatrix),
  (name: 'aligned', latex: r'\begin{aligned}a\end{aligned}', isNode: _isMatrix),
  (name: 'sum-limits', latex: r'\sum_{i=1}^{n}', isNode: _isBigOp),
  (name: 'prod-limits', latex: r'\prod_{i=1}^{n}', isNode: _isBigOp),
  (name: 'integral-limits', latex: r'\int_{0}^{1}', isNode: _isBigOp),
  (name: 'limit', latex: r'\lim_{x\to0}', isNode: _isBigOp),
  (
    name: 'matrix-in-fraction',
    latex: r'\frac{\begin{pmatrix}a\end{pmatrix}}{b}',
    isNode: _isMatrix,
  ),
];

/// Path, index and id of the LAST node matching [isNode] (the innermost one
/// when a structure is nested inside another matrix cell).
({List<SlotSegment> path, int index, String id})? _find(
  MathSlot slot,
  bool Function(MathNode) isNode, [
  List<SlotSegment> path = const <SlotSegment>[],
]) {
  ({List<SlotSegment> path, int index, String id})? found;
  for (var i = 0; i < slot.children.length; i++) {
    final child = slot.children[i];
    if (isNode(child)) {
      found = (path: List<SlotSegment>.of(path), index: i, id: child.id);
    }
    for (var s = 0; s < child.slots.length; s++) {
      final nested = _find(child.slots[s], isNode, <SlotSegment>[
        ...path,
        SlotSegment(child.id, s),
      ]);
      if (nested != null) found = nested;
    }
  }
  return found;
}

/// Rebuilds [document] with every slot on [path] truncated after the child
/// leading to the target, and the target slot after [index].
MathDocument _truncateAfter(
  MathDocument document,
  List<SlotSegment> path,
  int index,
) {
  MathSlot truncate(MathSlot slot, int depth) {
    final count = depth == path.length ? index + 1 : slot.children.length;
    final kept = slot.children.sublist(0, count);
    if (depth == path.length) return MathSlot(kept);
    final segment = path[depth];
    final childIndex = kept.indexWhere((c) => c.id == segment.nodeId);
    if (childIndex < 0 || segment.slotIndex >= kept[childIndex].slots.length) {
      return MathSlot(kept);
    }
    final child = kept[childIndex];
    final replacement = child.withSlot(
      segment.slotIndex,
      truncate(child.slots[segment.slotIndex], depth + 1),
    );
    return MathSlot(<MathNode>[
      ...kept.take(childIndex),
      replacement,
      ...kept.skip(childIndex + 1),
    ]);
  }

  return MathDocument(root: truncate(document.root, 0));
}

/// Rebuilds [document] with its root slot ending after [index].
MathDocument _truncateRoot(MathDocument document, int index) =>
    MathDocument(root: MathSlot(document.root.children.sublist(0, index + 1)));

/// Lays out [latex] in [box]'s field and returns the painted width.
Future<double> _width(
  WidgetTester tester,
  MathEditingController controller,
  RenderMathEditableBox box,
  String latex,
) async {
  controller.latex = latex;
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return box.size.width;
}

/// Truncation truth and measured carets for one structure in one position.
Future<void> _check(
  WidgetTester tester, {
  required _Structure structure,
  required String fullLatex,
  required double fontSize,
  required String position,
  required double scale,
}) async {
  final (c, box) = await pumpCaretField(
    tester,
    latex: fullLatex,
    fontSize: fontSize,
    width: 1600,
  );
  final document = c.document;
  final found = _find(document.root, structure.isNode);
  check(found, because: '${structure.name} not found in $fullLatex').isNotNull;
  final target = found!;
  final path = target.path;
  final index = target.index;

  final after = MathPosition(slotPath: path, offset: index + 1);
  final before = MathPosition(slotPath: path, offset: index);
  final caretAfter = box.hitMap.caretRect(after).left;
  final caretBefore = box.hitMap.caretRect(before).left;

  // Independent painted geometry: the right edge of the previous atom's tag
  // and the right edge of the target structure's last tagged content atom.
  final previousOffset = index - 1;
  final prevRight = previousOffset < 0
      ? double.negativeInfinity
      : box.hitMap.hitBoxes
            .where(
              (hit) =>
                  hit.position ==
                  MathPosition(slotPath: path, offset: previousOffset),
            )
            .map((hit) => hit.rect.right)
            .fold<double>(double.negativeInfinity, (a, b) => a > b ? a : b);
  final contentRight = box.hitMap.hitBoxes
      .where(
        (hit) =>
            hit.position.slotPath.length > path.length &&
            hit.position.slotPath[path.length].nodeId == target.id,
      )
      .map((hit) => hit.rect.right)
      .fold<double>(double.negativeInfinity, (a, b) => a > b ? a : b);

  // A root-level structure has an exact truncation truth. A nested one gets
  // two independently painted bounds: past its content shell, inside the
  // enclosing root child's laid-out width.
  final isRootLevel = path.isEmpty;
  final exactTruth = isRootLevel
      ? await _width(
          tester,
          c,
          box,
          _truncateAfter(document, path, index).toLatex(),
        )
      : null;
  final rootIndex = path.isEmpty
      ? index
      : document.root.children.indexWhere((n) => n.id == path.first.nodeId);
  check(
    rootIndex,
    because: '${structure.name}: enclosing root child not found',
  ).isGreaterThan(-1);
  final upper = isRootLevel
      ? exactTruth!
      : await _width(
          tester,
          c,
          box,
          _truncateRoot(document, rootIndex).toLatex(),
        );

  // Measurements stay in the assertion messages (no test output):
  // after=$caretAfter exact=$exactTruth contentRight=$contentRight
  // upper=$upper before=$caretBefore prevRight=$prevRight
  if (exactTruth != null) {
    check(
      (caretAfter - exactTruth).abs(),
      because:
          '${structure.name} $position @${scale}x $fullLatex: '
          'caret after=$caretAfter truth(width of truncated doc)=$exactTruth '
          'contentRight=$contentRight upper=$upper before=$caretBefore '
          'prevRight=$prevRight',
    ).isLessThan(1.0);
  } else {
    check(
      contentRight != double.negativeInfinity,
      because: '$position: no content box for ${structure.name}',
    ).isTrue;
    // `cases` and `aligned` have no right-hand shell (the cases brace and
    // the alignment columns end at the content edge), so equality is valid.
    final hasRightShell =
        structure.name != 'cases' && structure.name != 'aligned';
    check(
      hasRightShell
          ? caretAfter > contentRight + 1.0
          : caretAfter >= contentRight - 1.0,
      because:
          '${structure.name} $position @${scale}x: caret after '
          '$caretAfter must be outside its painted content $contentRight '
          '(upper=$upper before=$caretBefore prevRight=$prevRight)',
    ).isTrue;
    check(
      caretAfter,
      because:
          '${structure.name} $position @${scale}x: caret after '
          '$caretAfter must stay within the enclosing layout $upper',
    ).isLessThan(upper + 1.0);
  }
  check(
    caretBefore,
    because:
        '${structure.name} $position @${scale}x: caret before must '
        'not pass the caret after',
  ).isLessThan(caretAfter);
  if (prevRight != double.negativeInfinity) {
    check(
      caretBefore,
      because:
          '${structure.name} $position @${scale}x: caret '
          'before=$caretBefore must stay right of the previous atom '
          '($prevRight)',
    ).isGreaterThan(prevRight - 1.0);
  }
}

void main() {
  final positions = <(String, String Function(String))>[
    ('middle', (s) => 'x+$s+y'),
    ('inside-numerator', (s) => 'a+\\frac{x+$s}{b}+y'),
    ('inside-radicand', (s) => '\\sqrt{x+$s}+y'),
    ('inside-script', (s) => 'z^{x+$s}+y'),
    ('inside-cell', (s) => '\\begin{pmatrix}x+$s&c\\end{pmatrix}+y'),
  ];

  for (final scale in <double>[1.0, 2.0]) {
    group('structure extents at ${scale}x', () {
      for (final (position, wrap) in positions) {
        testWidgets('$position: caret after every structure hugs its shell', (
          tester,
        ) async {
          for (final structure in _structures) {
            await _check(
              tester,
              structure: structure,
              fullLatex: wrap(structure.latex),
              fontSize: 22 * scale,
              position: position,
              scale: scale,
            );
          }
        });
      }
    });
  }
}
