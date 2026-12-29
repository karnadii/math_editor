/// `insertStructure` keeps selected content in the requested semantic
/// slot (or after a big operator), keeps the caret valid, and replaces a
/// selection with a slotless node.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        BigOpNode,
        FractionNode,
        MathPosition,
        MathSelection,
        MathSlot,
        SymbolKind,
        SymbolNode;

MathSelection _allOf(String latex) => MathSelection(
  base: MathPosition(offset: 0),
  extent: MathPosition(offset: latex.length),
);

FractionNode _fraction(MathEditingController controller) => FractionNode(
  id: controller.ids.next(),
  numerator: MathSlot.empty,
  denominator: MathSlot.empty,
);

void main() {
  test('a selection wrapped into slot 0 keeps the caret after the content', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    controller.selection = _allOf('a+b');
    controller.insertStructure(_fraction(controller));

    check(controller.latex).equals(r'\frac{a+b}{}');
    check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
    check(controller.selection.extent.offset).equals(3);
  });

  test('a selection wrapped into slot 0 with slotIndex 1 enters slot 1', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    controller.selection = _allOf('a+b');
    controller.insertStructure(_fraction(controller), slotIndex: 1);

    check(controller.latex).equals(r'\frac{a+b}{}');
    check(controller.selection.extent.slotPath.single.slotIndex).equals(1);
    check(controller.selection.extent.offset).equals(0);
  });

  test('a slotless node with a selection replaces it without throwing', () {
    final controller = MathEditingController(initialLatex: 'a+b');
    controller.selection = _allOf('a+b');
    controller.insertStructure(
      SymbolNode(
        id: controller.ids.next(),
        value: '+',
        kind: SymbolKind.operator,
      ),
    );

    check(controller.latex).equals('+');
    check(controller.selection.extent.slotPath).isEmpty;
    check(controller.selection.extent.offset).equals(1);
  });

  for (final (label, operator, expected) in <(String, String, String)>[
    ('Sum', r'\sum', r'\sum_{}^{}x+1'),
    ('Integral', r'\int', r'\int_{}^{}x+1'),
    ('Limit', r'\lim', r'\lim_{}x+1'),
  ]) {
    test('$label puts a selection in its body, not its lower limit', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      controller.selection = _allOf('x+1');
      controller.insertStructure(
        controller.nodes.bigOp(
          operator,
          lower: MathSlot.empty,
          upper: operator == r'\lim' ? null : MathSlot.empty,
        ),
      );

      check(controller.latex).equals(expected);
      final op = controller.document.root.children.first as BigOpNode;
      check(op.lower!.isEmpty).isTrue;
      if (op.upper != null) check(op.upper!.isEmpty).isTrue;
      check(controller.document.root.length).equals(4);
      check(controller.selection.extent).equals(MathPosition(offset: 4));
    });
  }
}
