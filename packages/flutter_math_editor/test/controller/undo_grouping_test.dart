/// Structural edits start a new undo group instead of coalescing with typing. Every assertion checks LaTeX, caret and undo depth.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show CommandModeController;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        MathPosition,
        MathSelection,
        MatrixNode,
        ScriptNode,
        SlotSegment,
        SymbolKind,
        SymbolNode;

/// Types [characters] as one coalesced run through the typing API.
void _type(MathEditingController controller, String characters) {
  for (final codeUnit in characters.codeUnits) {
    controller.insertSymbol(String.fromCharCode(codeUnit));
  }
}

void main() {
  group('structural edits start a new undo group', () {
    test('`/` separates typing from the following typing', () {
      final controller = MathEditingController();
      _type(controller, 'ab');
      check(controller.undoDepth).equals(1);
      check(controller.latex).equals('ab');

      controller.typeCharacter('/');
      check(controller.undoDepth).equals(2);
      check(controller.latex).equals(r'\frac{ab}{}');
      final fraction = controller.document.root.children.single as FractionNode;
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );

      controller.insertSymbol('2');
      check(controller.undoDepth).equals(3);
      check(controller.latex).equals(r'\frac{ab}{2}');

      controller.undo();
      check(controller.latex).equals(r'\frac{ab}{}');
      check(controller.undoDepth).equals(2);
      controller.undo();
      check(controller.latex).equals('ab');
    });

    for (final (character, expected) in <(String, String)>[
      ('^', r'x^{}'),
      ('_', r'x_{}'),
    ]) {
      test('`$character` separates typing from the following typing', () {
        final controller = MathEditingController();
        _type(controller, 'x');
        check(controller.undoDepth).equals(1);

        controller.typeCharacter(character);
        check(controller.undoDepth).equals(2);
        check(controller.latex).equals(expected);
        final script = controller.document.root.children.last as ScriptNode;
        check(controller.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(script.id, 0)],
            offset: 0,
          ),
        );

        controller.insertSymbol('1');
        check(controller.undoDepth).equals(3);
        check(controller.latex).equals(expected.replaceFirst('{}', '1'));
      });
    }

    test('an opening delimiter separates typing from the following typing', () {
      final controller = MathEditingController();
      _type(controller, 'x');
      check(controller.undoDepth).equals(1);

      controller.typeCharacter('(');
      check(controller.undoDepth).equals(2);
      check(controller.latex).equals(r'x\left(\right)');
      final delimiter = controller.document.root.children.last;
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(delimiter.id, 0)],
          offset: 0,
        ),
      );

      controller.insertSymbol('y');
      check(controller.undoDepth).equals(3);
      check(controller.latex).equals(r'x\left(y\right)');
    });

    test(
      'a structural Backspace separates typing from the following typing',
      () {
        final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
        _type(controller, 'c');
        check(controller.undoDepth).equals(1);
        check(controller.latex).equals(r'\frac{a}{b}c');

        final fraction =
            controller.document.root.children.first as FractionNode;
        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
            offset: 0,
          ),
        );

        // Moves only the caret: it must push no undo snapshot.
        controller.smartBackspace();
        check(controller.selection.isCollapsed).isTrue;
        check(controller.undoDepth).equals(1);

        // The next press deletes one plain atom inside the structure.
        controller.smartBackspace();
        check(controller.undoDepth).equals(2);
        check(controller.latex).equals(r'\frac{}{b}c');
        check(controller.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
            offset: 0,
          ),
        );

        // The caret stays in the numerator, so the next character lands there.
        controller.insertSymbol('d');
        check(controller.undoDepth).equals(3);
        check(controller.latex).equals(r'\frac{d}{b}c');
        check(controller.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
            offset: 1,
          ),
        );
      },
    );

    test('a command commit starts a new undo group', () {
      final controller = MathEditingController();
      _type(controller, 'x');
      check(controller.undoDepth).equals(1);

      final commandMode = CommandModeController(controller);
      check(commandMode.handleCharacter(r'\')).isTrue;
      for (final codeUnit in 'pm'.codeUnits) {
        check(commandMode.handleCharacter(String.fromCharCode(codeUnit)))
            .isTrue;
      }
      check(commandMode.handleCharacter(' ')).isTrue;

      check(controller.undoDepth).equals(2);
      check(controller.latex).equals(r'x\pm');
      final committed = controller.document.root.children.last;
      check(committed is SymbolNode).isTrue;
      check((committed as SymbolNode).kind).equals(SymbolKind.operator);

      // The encoder separates a command from the following variable.
      _type(controller, 'y');
      check(controller.undoDepth).equals(3);
      check(controller.latex).equals(r'x\pm y');
    });

    test('matrix row and column edits start new undo groups', () {
      final controller = MathEditingController();
      check(controller.undoDepth).equals(0);
      controller.insertMatrix('pmatrix');
      check(controller.undoDepth).equals(1);
      _type(controller, 'a');
      check(controller.undoDepth).equals(2);

      controller.addMatrixRow();
      check(controller.undoDepth).equals(3);
      final afterRow = controller.document.root.children.single as MatrixNode;
      check(afterRow.rows.length).equals(3);
      check(controller.selection.extent.offset).equals(0);

      _type(controller, 'b');
      check(controller.undoDepth).equals(4);

      controller.removeMatrixColumn();
      check(controller.undoDepth).equals(5);
      final afterColumn =
          controller.document.root.children.single as MatrixNode;
      check(afterColumn.rows.every((row) => row.length == 1)).isTrue;
    });
  });
}
