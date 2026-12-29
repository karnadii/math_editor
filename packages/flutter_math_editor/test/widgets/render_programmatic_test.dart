import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show EditorState, MathPosition, MathSelection;

void main() {
  test('setting a different latex clears undo and redo history', () {
    final controller = MathEditingController(initialLatex: 'x');
    controller.insertSymbol('y');
    check(controller.canUndo).isTrue;
    controller.undo();
    check(controller.canRedo).isTrue;

    controller.latex = r'\frac{a}{b}';
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
    check(controller.undoDepth).equals(0);
  });

  test('setting a different value clears undo and redo history', () {
    final controller = MathEditingController(initialLatex: 'x');
    controller.insertSymbol('y');
    check(controller.canUndo).isTrue;

    final other = MathEditingController(initialLatex: r'\frac{a}{b}');
    controller.value = other.value;

    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
    check(controller.latex).equals(r'\frac{a}{b}');
  });

  test('assigning the identical latex keeps undo and redo history', () {
    final controller = MathEditingController(initialLatex: 'x');
    controller.insertSymbol('y');
    final undoBefore = controller.undoDepth;
    check(controller.canUndo).isTrue;

    // Echoing the controller's own value back in is a no-op: no history loss
    // and no caret jump to the end of the document.
    final selectionBefore = controller.selection;
    controller.latex = controller.latex;
    check(controller.undoDepth).equals(undoBefore);
    check(controller.canUndo).isTrue;
    check(controller.selection).equals(selectionBefore);

    controller.undo();
    check(controller.canRedo).isTrue;
    controller.latex = controller.latex;
    check(controller.canRedo).isTrue;
  });

  test('assigning an identical value keeps undo and redo history', () {
    final controller = MathEditingController(initialLatex: 'x');
    controller.insertSymbol('y');
    final before = controller.value;
    final undoBefore = controller.undoDepth;

    // A freshly built but deeply equal state must be a no-op too.
    controller.value = EditorState(
      document: before.document,
      selection: before.selection,
    );
    check(controller.undoDepth).equals(undoBefore);
    check(controller.canUndo).isTrue;
  });

  test('a selection-only value change keeps undo and redo history '
      '', () {
    final controller = MathEditingController(initialLatex: 'xy');
    controller.insertSymbol('z');
    check(controller.canUndo).isTrue;
    final undoBefore = controller.undoDepth;

    controller.value = EditorState(
      document: controller.document,
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );

    check(controller.undoDepth).equals(undoBefore);
    check(controller.canUndo).isTrue;
    check(controller.selection.extent.offset).equals(0);
    check(controller.latex).equals('xyz');
  });

  testWidgets('caret scroll margin scales with font size and text scale', (
    tester,
  ) async {
    Widget app({double? fontSize, double textScale = 1}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SizedBox(
            width: 200,
            child: MathField(style: MathFieldStyle(fontSize: fontSize)),
          ),
        ),
      ),
    );

    await tester.pumpWidget(app(fontSize: 22));
    final state = tester.state<MathFieldState>(find.byType(MathField));
    final baseMargin = state.scrollMargin;
    check(baseMargin).isGreaterThan(12);

    await tester.pumpWidget(app(fontSize: 44));
    await tester.pump();
    final doubled = state.scrollMargin;
    check(doubled).isCloseTo(baseMargin * 2, 1e-6);

    await tester.pumpWidget(app(fontSize: 22, textScale: 2));
    await tester.pump();
    final scaled = state.scrollMargin;
    check(scaled).isCloseTo(doubled, 1e-6);
  });
}
