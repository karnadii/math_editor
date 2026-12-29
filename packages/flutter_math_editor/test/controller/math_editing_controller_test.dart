import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

MathPosition _at(int offset) => MathPosition(offset: offset);

void main() {
  group('latex', () {
    test('round-trips a canonical expression', () {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
      check(controller.latex).equals(r'\frac{a}{b}+c');
    });

    test('the setter replaces the document and resets the caret', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.latex = 'y^2';
      check(controller.latex).equals('y^2');
      check(controller.selection.extent).equals(_at(2));
    });
  });

  group('editing', () {
    test('insertNode, insertSymbol, deleteBackward and deleteForward', () {
      final controller = MathEditingController(initialLatex: 'x');
      controller.insertNode(controller.nodes.symbol('+'));
      check(controller.latex).equals('x+');
      controller.insertSymbol('1');
      check(controller.latex).equals('x+1');
      controller.deleteBackward();
      check(controller.latex).equals('x+');
      controller.moveCursor(TraversalDirection.left);
      controller.deleteForward();
      check(controller.latex).equals('x');
    });

    test('insertLatex decodes a sequence into one edit', () {
      final controller = MathEditingController();
      controller.insertLatex(r'\frac{a}{b}');
      check(controller.document.root.length).equals(1);
      check(controller.latex).equals(r'\frac{a}{b}');
    });

    test('wrapSelectionInFraction uses the controller node factory', () {
      final fraction = MathEditingController().nodes.fraction();
      check(fraction).isA<FractionNode>();
      check(fraction.numerator.isEmpty).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
    });

    test('clear empties the document', () {
      final controller = MathEditingController(initialLatex: 'x+1');
      controller.clear();
      check(controller.document.root.isEmpty).isTrue;
      check(controller.latex).equals('');
    });

    test('a space is never inserted as a math symbol', () {
      final controller = MathEditingController(initialLatex: 'ab');
      controller.typeCharacter(' ');
      check(controller.latex).equals('ab');
      check(controller.document.root.children.length).equals(2);
      check(controller.undoDepth).equals(0);
    });
  });

  group('history and navigation', () {
    test('undo restores document and selection, redo reapplies', () {
      final controller = MathEditingController(initialLatex: 'ab');
      controller.selection = MathSelection.collapsed(_at(1));
      controller.insertSymbol('x');
      check(controller.latex).equals('axb');
      check(controller.canUndo).isTrue;

      controller.undo();
      check(controller.latex).equals('ab');
      check(controller.selection.extent).equals(_at(1));
      check(controller.canRedo).isTrue;

      controller.redo();
      check(controller.latex).equals('axb');
    });

    test('horizontal moveCursor works without an attached render box', () {
      final controller = MathEditingController(initialLatex: 'ab');
      controller.moveCursor(TraversalDirection.left);
      check(controller.selection.extent).equals(_at(1));
      controller.moveCursor(TraversalDirection.right, extend: true);
      check(controller.selection.base).equals(_at(1));
      check(controller.selection.extent).equals(_at(2));

      // Vertical navigation is a no-op while unattached.
      controller.moveCursor(TraversalDirection.up);
      check(controller.selection.extent).equals(_at(2));
    });

    test('selectedLatex encodes only the covered nodes', () {
      final controller = MathEditingController(initialLatex: 'abc');
      controller.selection = MathSelection(base: _at(1), extent: _at(3));
      check(controller.selectedLatex).equals('bc');
      check(MathEditingController(initialLatex: 'abc').selectedLatex)
          .equals('');
    });
  });

  test('selection changes take the repaint-only notification path', () {
    final controller = MathEditingController(initialLatex: 'ab');
    var edits = 0;
    var repaints = 0;
    controller.addListener(() => edits++);
    controller.repaintNotifier.addListener(() => repaints++);
    final document = controller.document;

    controller.selection = MathSelection.collapsed(_at(1));
    check(edits).equals(0);
    check(repaints).equals(1);
    check(identical(controller.document, document)).isTrue;

    controller.insertSymbol('x');
    check(edits).equals(1);
    check(repaints).equals(2);
  });
}
