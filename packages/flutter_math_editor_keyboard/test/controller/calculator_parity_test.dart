/// Calculator parity options at the controller and widget level:
/// visual Left/Right, Space-as-Tab, sum prefill, matrix placeholder
/// growth/pruning, digit grouping and the visual cases comma.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show RenderMathEditable, RenderMathEditableBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show InputDecoration, MaterialApp, Scaffold;
import 'package:flutter_math_editor_keyboard/src/controller_keyboard_input.dart'
    show ControllerKeyboardInput;
import 'package:math_editor_core/math_editor_core.dart'
    show
        BigOpNode,
        EditorState,
        MathConstructPolicy,
        MathPosition,
        MathSelection,
        MathSlot,
        SlotSegment;

/// Sets a collapsed caret selection on [controller].
void _caret(MathEditingController controller, MathPosition position) =>
    controller.selection = MathSelection.collapsed(position);

String _fractionId(MathEditingController controller) =>
    controller.document.root.children[2].id;

void main() {
  group('visual Left/Right', () {
    test('calculator policy skips the denominator horizontally', () {
      final controller = MathEditingController(
        initialLatex: r'a+\frac{b}{c}+d',
        constructPolicy: MathConstructPolicy.calculator,
      );
      final fractionId = _fractionId(controller);
      _caret(controller, MathPosition(offset: 2));

      check(controller.moveCursor(TraversalDirection.right)).isTrue;
      check(controller.selection.extent.slotPath)
          .deepEquals([SlotSegment(fractionId, 0)]);
      check(controller.selection.extent.offset).equals(0);

      check(controller.moveCursor(TraversalDirection.right)).isTrue;
      check(controller.selection.extent.offset).equals(1);

      // Right out of the numerator skips the denominator entirely.
      check(controller.moveCursor(TraversalDirection.right)).isTrue;
      check(controller.selection.extent.slotPath).isEmpty;
      check(controller.selection.extent.offset).equals(3);
    });

    test('Left into a fraction goes up into the numerator', () {
      final controller = MathEditingController(
        initialLatex: r'a+\frac{b}{c}+d',
        constructPolicy: MathConstructPolicy.calculator,
      );
      final fractionId = _fractionId(controller);
      _caret(controller, MathPosition(offset: 3));

      check(controller.moveCursor(TraversalDirection.left)).isTrue;
      check(controller.selection.extent.slotPath)
          .deepEquals([SlotSegment(fractionId, 0)]);
      check(controller.selection.extent.offset).equals(1);
    });

    test('the default policy keeps the linear walk into the denominator', () {
      final controller = MathEditingController(
        initialLatex: r'a+\frac{b}{c}+d',
      );
      final fractionId = _fractionId(controller);
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(fractionId, 0)], offset: 1),
      );

      check(controller.moveCursor(TraversalDirection.right)).isTrue;
      check(controller.selection.extent.slotPath)
          .deepEquals([SlotSegment(fractionId, 1)]);
    });
  });

  group('Space-as-Tab', () {
    test('space escapes the numerator like Tab under the policy', () {
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}',
        constructPolicy: MathConstructPolicy.calculator,
      );
      final fractionId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(fractionId, 0)], offset: 0),
      );

      controller.typeCharacter(' ');

      check(controller.selection.extent.slotPath).isEmpty;
      check(controller.selection.extent.offset).equals(1);
    });

    test('space is only a typed-name boundary by default', () {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      final fractionId = controller.document.root.children.single.id;
      final inside = MathPosition(
        slotPath: [SlotSegment(fractionId, 0)],
        offset: 0,
      );
      _caret(controller, inside);

      controller.typeCharacter(' ');

      check(controller.selection.extent).equals(inside);
    });

    test('space at the root does not escape under the policy', () {
      final controller = MathEditingController(
        initialLatex: 'ab',
        constructPolicy: MathConstructPolicy.calculator,
      );
      _caret(controller, MathPosition(offset: 1));

      controller.typeCharacter(' ');

      check(controller.selection.extent).equals(MathPosition(offset: 1));
    });
  });

  group('sum lower-limit prefill', () {
    BigOpNode sum(MathEditingController controller) => BigOpNode(
      id: controller.ids.next(),
      operator: r'\sum',
      lower: MathSlot.empty,
      upper: MathSlot.empty,
    );

    test('insertStructure prefills n= and lands after it', () {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.calculator,
      );
      controller.insertStructure(sum(controller));

      check(controller.latex).contains('_{n=}');
      check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
      check(controller.selection.extent.offset).equals(2);
    });

    test('insertStructure leaves limits empty by default', () {
      final controller = MathEditingController();
      controller.insertStructure(sum(controller));

      check(controller.latex).equals(r'\sum_{}^{}');
      check(controller.selection.extent.offset).equals(0);
    });
  });

  group('matrix placeholder growth and pruning', () {
    test('typing in the last cell grows placeholders; leaving prunes', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
        constructPolicy: const MathConstructPolicy(autoGrowMatrix: true),
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 3)], offset: 1),
      );

      controller.typeCharacter('5');
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&\\3&45&\\&&\end{pmatrix}');

      _caret(controller, MathPosition(offset: 0));
      check(controller.latex).equals(r'\begin{pmatrix}1&2\\3&45\end{pmatrix}');

      // Pruning rode its own undo step: undo restores the grown grid.
      controller.undo();
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&\\3&45&\\&&\end{pmatrix}');
    });

    // Selection-only value= must prune too.
    test('value= selection-only assignment prunes placeholders', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
        constructPolicy: const MathConstructPolicy(autoGrowMatrix: true),
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 3)], offset: 1),
      );
      controller.typeCharacter('5');
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&\\3&45&\\&&\end{pmatrix}');

      controller.value = EditorState(
        document: controller.document,
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      check(controller.latex).equals(r'\begin{pmatrix}1&2\\3&45\end{pmatrix}');
    });

    // Explicit add/remove ops produce exactly the
    // requested grid; placeholder growth must not compose on top.
    test('explicit remove/add ops bypass placeholder growth', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
        constructPolicy: const MathConstructPolicy(autoGrowMatrix: true),
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 2)], offset: 1),
      );
      controller.removeMatrixRow();
      check(controller.latex).equals(r'\begin{pmatrix}1&2\end{pmatrix}');

      controller.addMatrixColumn();
      // Caret landed in column 0 after the removal, so the new empty
      // column is inserted after it — and no placeholder row regrows.
      check(controller.latex).equals(r'\begin{pmatrix}1&&2\end{pmatrix}');

      // Direct add/remove in the other dimensions also stay exact.
      controller.addMatrixRow();
      check(controller.latex).equals(r'\begin{pmatrix}1&&2\\&&\end{pmatrix}');
      controller.removeMatrixColumn();
      check(controller.latex).equals(r'\begin{pmatrix}&2\\&\end{pmatrix}');
    });

    test('without the policy the grid is left alone', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 3)], offset: 1),
      );

      controller.typeCharacter('5');
      check(controller.latex).equals(r'\begin{pmatrix}1&2\\3&45\end{pmatrix}');
    });
  });

  // The standalone adapter must respect text mode
  // for Space even when spaceEscapesBlock is on.
  group('standalone adapter text mode', () {
    test('space inside a text node inserts a space, not an escape', () {
      final controller = MathEditingController(
        initialLatex: r'\text{ab}',
        constructPolicy: const MathConstructPolicy(spaceEscapesBlock: true),
      );
      final textId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(textId, 0)], offset: 1),
      );
      ControllerKeyboardInput(controller).typeCharacter(' ');
      check(controller.latex).equals(r'\text{a\ b}');
      // Caret stayed inside the text node.
      check(controller.selection.extent.slotPath)
          .deepEquals([SlotSegment(textId, 0)]);
    });
  });

  // Insertion reports success honestly.
  group('insertTemplate result', () {
    test('rejected templates return false and leave the document', () {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.calculator,
      );
      final templates = MathTemplateCatalog.standard.templates;
      final matrix = templates.firstWhere((t) => t.id == 'pmatrix');
      check(controller.insertTemplate(matrix)).isFalse;
      check(controller.latex).equals('');

      final fraction = templates.firstWhere((t) => t.id == 'fraction');
      check(controller.insertTemplate(fraction)).isTrue;
      check(controller.latex).contains(r'\frac');
    });
  });

  group('display options', () {
    Widget host(MathEditingController controller) => MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          decoration: const InputDecoration(),
        ),
      ),
    );

    RenderMathEditableBox boxOf(WidgetTester tester) => tester
        .renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

    testWidgets('digit grouping widens the painted number only', (
      tester,
    ) async {
      final plain = MathEditingController(initialLatex: '1234567');
      await tester.pumpWidget(host(plain));
      final plainWidth = boxOf(tester).size.width;

      final grouped = MathEditingController(
        initialLatex: '1234567',
        constructPolicy: const MathConstructPolicy(groupDigits: true),
      );
      await tester.pumpWidget(host(grouped));
      final groupedWidth = boxOf(tester).size.width;

      check(groupedWidth).isGreaterThan(plainWidth);
      check(grouped.latex).equals('1234567');
    });

    testWidgets('visual cases comma widens the row without serializing', (
      tester,
    ) async {
      const latex = r'\begin{cases}x&x>0\\-x&x\le0\end{cases}';
      final plain = MathEditingController(initialLatex: latex);
      await tester.pumpWidget(host(plain));
      final plainWidth = boxOf(tester).size.width;

      final comma = MathEditingController(
        initialLatex: latex,
        constructPolicy: const MathConstructPolicy(visualCasesComma: true),
      );
      await tester.pumpWidget(host(comma));
      final commaWidth = boxOf(tester).size.width;

      check(commaWidth).isGreaterThan(plainWidth);
      check(comma.latex).equals(latex);
    });
  });
}
