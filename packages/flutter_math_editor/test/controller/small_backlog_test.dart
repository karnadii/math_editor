/// Small-backlog items at the controller/widget level.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        LatexCodec,
        LatexDecodeException,
        MathConstructPolicy,
        MathPosition,
        MathSelection,
        SlotSegment;

void _caret(MathEditingController controller, MathPosition position) =>
    controller.selection = MathSelection.collapsed(position);

void main() {
  group('duplicate matrix row/column', () {
    test('duplicateMatrixRow copies with fresh ids in one undo step', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 0)], offset: 0),
      );
      controller.duplicateMatrixRow();
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2\\1&2\\3&4\end{pmatrix}');
      // Caret in the copy's first cell (row 1, col 0 → slotIndex 2).
      check(controller.selection.extent.slotPath.single.slotIndex).equals(2);
      controller.undo();
      check(controller.latex).equals(r'\begin{pmatrix}1&2\\3&4\end{pmatrix}');
    });

    test('duplicateMatrixColumn copies right in one undo step', () {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
      );
      final matrixId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(matrixId, 3)], offset: 0),
      );
      controller.duplicateMatrixColumn();
      // Every row gains a copy of its cell in the caret column.
      check(controller.latex)
          .equals(r'\begin{pmatrix}1&2&2\\3&4&4\end{pmatrix}');
      controller.undo();
      check(controller.latex).equals(r'\begin{pmatrix}1&2\\3&4\end{pmatrix}');
    });
  });

  group('max construct depth guard', () {
    test('edits up to the limit succeed, beyond it are rejected', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(maxConstructDepth: 2),
      );
      controller.insertFraction();
      check(controller.latex).equals(r'\frac{}{}');
      controller.typeCharacter('a');
      check(controller.latex).equals(r'\frac{a}{}');
      // Caret is in the numerator; nesting another fraction there would
      // reach depth 3 and must be refused without touching the document.
      controller.insertFraction();
      check(controller.latex).equals(r'\frac{a}{}');
    });

    test('inserting a nested structure beyond the limit is rejected', () {
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}',
        constructPolicy: const MathConstructPolicy(maxConstructDepth: 2),
      );
      final fractionId = controller.document.root.children.single.id;
      _caret(
        controller,
        MathPosition(slotPath: [SlotSegment(fractionId, 0)], offset: 1),
      );
      controller.insertFraction();
      // Depth would become 3; the edit is refused wholesale.
      check(controller.latex).equals(r'\frac{a}{b}');
    });

    test('latex= beyond the limit throws before touching state', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(maxConstructDepth: 2),
      );
      check(() {
        controller.latex = r'\frac{\frac{a}{b}}{c}';
      }).throws<LatexDecodeException>();
      check(controller.latex).equals('');
    });

    test('unlimited by default', () {
      final controller = MathEditingController();
      controller.latex = r'\frac{\frac{a}{b}}{c}';
      check(controller.latex).equals(r'\frac{\frac{a}{b}}{c}');
    });

    test('transient raw-source commits refuse over-deep documents', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(maxConstructDepth: 1),
      );
      final host = ControllerHostBinding.of(controller);
      final baseline = controller.value;
      check(host.beginTransientEdit(baseline)).isTrue;
      final overDeep = EditorState(
        document: LatexCodec.decode(r'\frac{\frac{a}{b}}{c}'),
        selection: baseline.selection,
      );
      // Depth 3 > limit 1: refused, transaction left for the caller to
      // cancel back to the baseline (the _commitRawEdit path).
      check(host.commitTransientEdit(overDeep)).isFalse;
      check(host.hasTransientEdit).isTrue;
      check(host.cancelTransientEdit()).isTrue;
      check(controller.value).equals(baseline);
      check(controller.canUndo).isFalse;

      // A within-limit commit still installs and pushes one undo entry.
      check(host.beginTransientEdit(baseline)).isTrue;
      final shallow = EditorState(
        document: LatexCodec.decode('a'),
        selection: baseline.selection,
      );
      check(host.commitTransientEdit(shallow)).isTrue;
      check(controller.latex).equals('a');
      check(controller.canUndo).isTrue;
    });
  });

  group('auto-parenthesized functions and script operand', () {
    test('typed sin opens an argument group under the policy', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(
          autoParenthesizeFunctions: true,
        ),
      );
      controller.typeCharacter('s');
      controller.typeCharacter('i');
      controller.typeCharacter('n');
      controller.typeCharacter(' ');
      check(controller.latex).contains(r'\sin');
      check(controller.selection.extent.slotPath.isNotEmpty).isTrue;
      controller.typeCharacter('x');
      check(controller.latex).contains(r'\sin');
      check(controller.latex).contains('x');
    });

    test('insertCalculatorFunction nests inside materialized parens', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(
          autoParenthesizeFunctions: true,
        ),
      );
      controller.typeCharacter('s');
      controller.typeCharacter('i');
      controller.typeCharacter('n');
      controller.insertCalculatorFunction('f');
      check(controller.latex)
          .equals(r'\sin\left(\operatorname{f}\left(\right)\right)');
    });

    test('supSubsRequireOperand refuses a leading superscript', () {
      final controller = MathEditingController(
        constructPolicy: const MathConstructPolicy(supSubsRequireOperand: true),
      );
      controller.typeCharacter('^');
      check(controller.latex).equals('');
      controller.typeCharacter('a');
      controller.typeCharacter('^');
      check(controller.latex).equals(r'a^{}');
    });
  });

  group('Ctrl+Backspace/Delete and Ctrl+Home/End', () {
    Future<MathEditingController> pumpField(WidgetTester tester) async {
      final controller = MathEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathField(controller: controller)),
        ),
      );
      await tester.tap(find.byType(MathField));
      await tester.pump();
      return controller;
    }

    Future<void> ctrlPress(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
    }

    testWidgets('Ctrl+Backspace deletes to the slot start', (tester) async {
      final controller = await pumpField(tester);
      controller.typeCharacter('a');
      controller.typeCharacter('b');
      controller.typeCharacter('c');
      check(controller.latex).equals('abc');

      await ctrlPress(tester, LogicalKeyboardKey.backspace);
      check(controller.latex).equals('');

      controller.undo();
      check(controller.latex).equals('abc');
    });

    testWidgets('Ctrl+Delete deletes to the slot end', (tester) async {
      final controller = await pumpField(tester);
      controller.typeCharacter('a');
      controller.typeCharacter('b');
      controller.typeCharacter('c');
      controller.selection = MathSelection.collapsed(MathPosition(offset: 1));

      await ctrlPress(tester, LogicalKeyboardKey.delete);
      check(controller.latex).equals('a');
    });

    testWidgets('Ctrl+Home/End jump to the document edges', (tester) async {
      final controller = await pumpField(tester);
      controller.latex = r'a+\frac{b}{c}';
      final fraction = controller.document.root.children[2];

      await ctrlPress(tester, LogicalKeyboardKey.home);
      check(controller.selection.extent).equals(MathPosition(offset: 0));

      await ctrlPress(tester, LogicalKeyboardKey.end);
      // Linear order ends after the fraction, at the root.
      check(controller.selection.extent).equals(MathPosition(offset: 3));
      check(fraction.id).isNotNull;
    });
  });
}
