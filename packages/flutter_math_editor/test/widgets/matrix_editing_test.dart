/// Matrix grid editing through the controller and real hardware keys.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart'
    show MatrixEditing, MatrixLocation;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, MatrixNode, SlotSegment;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focusNode),
      ),
    ),
  );
  focusNode.requestFocus();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
}

MatrixNode _matrix(MathEditingController controller) =>
    controller.document.root.children.single as MatrixNode;

MatrixLocation _caretCell(MathEditingController controller) =>
    MatrixEditing.locate(controller.value)!;

void main() {
  group('controller matrix API', () {
    testWidgets('insertMatrix inserts a canonical grid and enters it', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      controller.insertMatrix('pmatrix', rows: 2, cols: 3);
      await tester.pump();

      check(controller.latex).equals(r'\begin{pmatrix}&&\\&&\end{pmatrix}');
      check(_matrix(controller).environment).equals('pmatrix');
      check(_caretCell(controller).cellIndex).equals(0);
      check(controller.canUndo).isTrue;
    });

    testWidgets('add and remove a row', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('bmatrix', rows: 2, cols: 2);
      await tester.pump();

      controller.addMatrixRow();
      await tester.pump();
      check(_matrix(controller).rows.length).equals(3);
      check(_caretCell(controller).row).equals(1);

      controller.removeMatrixRow();
      await tester.pump();
      check(_matrix(controller).rows.length).equals(2);
      check(_caretCell(controller).row).equals(1);

      controller.undo();
      await tester.pump();
      check(_matrix(controller).rows.length).equals(3);
    });

    testWidgets('add and remove a column', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('matrix', rows: 2, cols: 2);
      await tester.pump();

      controller.addMatrixColumn();
      await tester.pump();
      check(_matrix(controller).rows.first.length).equals(3);
      check(_caretCell(controller).column).equals(1);

      controller.removeMatrixColumn();
      await tester.pump();
      check(_matrix(controller).rows.first.length).equals(2);
      check(_caretCell(controller).column).equals(1);

      controller.undo();
      await tester.pump();
      check(_matrix(controller).rows.first.length).equals(3);
    });
  });

  group('matrix keyboard shortcuts', () {
    testWidgets('Ctrl+Enter adds a row', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('pmatrix', rows: 2, cols: 2);
      await tester.pump();

      await _press(
        tester,
        LogicalKeyboardKey.enter,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(_matrix(controller).rows.length).equals(3);
      check(_caretCell(controller).row).equals(1);
      check(controller.latex).equals(r'\begin{pmatrix}&\\&\\&\end{pmatrix}');
    });

    testWidgets('Ctrl+, adds a column', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('pmatrix', rows: 2, cols: 2);
      await tester.pump();

      await _press(
        tester,
        LogicalKeyboardKey.comma,
        modifier: LogicalKeyboardKey.controlLeft,
      );

      check(_matrix(controller).rows.first.length).equals(3);
      check(_caretCell(controller).column).equals(1);
      check(controller.latex).equals(r'\begin{pmatrix}&&\\&&\end{pmatrix}');
    });

    testWidgets('Cmd variants work on macOS', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('matrix', rows: 1, cols: 1);
      await tester.pump();

      await _press(
        tester,
        LogicalKeyboardKey.numpadEnter,
        modifier: LogicalKeyboardKey.metaLeft,
      );
      check(_matrix(controller).rows.length).equals(2);

      await _press(
        tester,
        LogicalKeyboardKey.comma,
        modifier: LogicalKeyboardKey.metaLeft,
      );
      check(_matrix(controller).rows.first.length).equals(2);
    });

    testWidgets('the shortcuts are undoable', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('matrix', rows: 1, cols: 1);
      await tester.pump();

      await _press(
        tester,
        LogicalKeyboardKey.enter,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(_matrix(controller).rows.length).equals(2);

      controller.undo();
      await tester.pump();
      check(_matrix(controller).rows.length).equals(1);
    });
  });

  group('cell navigation', () {
    testWidgets('left and right arrows cross cells', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      await _pumpField(tester, controller);
      final matrix = _matrix(controller);
      // Place the caret explicitly in the first cell.
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();
      check(_caretCell(controller).cellIndex).equals(0);

      await _press(tester, LogicalKeyboardKey.arrowRight);
      check(_caretCell(controller).cellIndex).equals(1);

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(_caretCell(controller).cellIndex).equals(0);
    });

    testWidgets('Tab jumps between empty cells', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('matrix', rows: 1, cols: 2);
      await tester.pump();
      check(_caretCell(controller).cellIndex).equals(0);

      await _press(tester, LogicalKeyboardKey.tab);
      check(_caretCell(controller).cellIndex).equals(1);
    });

    testWidgets('down moves from one row to the next', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      await _pumpField(tester, controller);
      final matrix = _matrix(controller);
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();

      await _press(tester, LogicalKeyboardKey.arrowDown);
      final location = MatrixEditing.locate(controller.value);
      check(location).isNotNull;
      check(location!.row).equals(1);
    });
  });

  group('remove row/column from the keyboard', () {
    for (final environment in const <String>['pmatrix', 'cases', 'aligned']) {
      testWidgets('$environment: Ctrl+Shift+Enter removes the caret row', (
        tester,
      ) async {
        final controller = MathEditingController(
          initialLatex:
              '\\begin{$environment}ab&cd\\\\ef&gh'
              '\\end{$environment}',
        );
        await _pumpField(tester, controller);
        final matrix = _matrix(controller);
        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 2)],
            offset: 0,
          ),
        );
        await tester.pump();

        await _press(
          tester,
          LogicalKeyboardKey.enter,
          modifier: LogicalKeyboardKey.controlLeft,
          shift: true,
        );

        check(_matrix(controller).rows.length).equals(1);
        check(_caretCell(controller).row).equals(0);
        // The caret sat in row 1, so that row is the one removed.
        check(controller.latex)
            .equals('\\begin{$environment}ab&cd\\end{$environment}');
      });

      testWidgets('$environment: Cmd variants remove row and column', (
        tester,
      ) async {
        final controller = MathEditingController(
          initialLatex:
              '\\begin{$environment}ab&cd\\\\ef&gh'
              '\\end{$environment}',
        );
        await _pumpField(tester, controller);
        final matrix = _matrix(controller);
        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 0,
          ),
        );
        await tester.pump();

        await _press(
          tester,
          LogicalKeyboardKey.numpadEnter,
          modifier: LogicalKeyboardKey.metaLeft,
          shift: true,
        );
        check(_matrix(controller).rows.length).equals(1);

        await _press(
          tester,
          LogicalKeyboardKey.period,
          modifier: LogicalKeyboardKey.metaLeft,
        );
        check(_matrix(controller).rows.first.length).equals(1);
      });

      testWidgets('$environment: Ctrl+. removes the caret column', (
        tester,
      ) async {
        final controller = MathEditingController(
          initialLatex:
              '\\begin{$environment}ab&cd\\\\ef&gh'
              '\\end{$environment}',
        );
        await _pumpField(tester, controller);
        final matrix = _matrix(controller);
        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 1)],
            offset: 0,
          ),
        );
        await tester.pump();

        await _press(
          tester,
          LogicalKeyboardKey.period,
          modifier: LogicalKeyboardKey.controlLeft,
        );

        check(_matrix(controller).rows.every((row) => row.length == 1)).isTrue;
        check(_caretCell(controller).column).equals(0);
        check(controller.latex)
            .equals('\\begin{$environment}ab\\\\ef\\end{$environment}');
      });
    }
  });

  group('cell-to-cell movement', () {
    for (final environment in const <String>['pmatrix', 'cases', 'aligned']) {
      testWidgets('$environment: Ctrl+ArrowLeft/Right jump between cells', (
        tester,
      ) async {
        final controller = MathEditingController(
          initialLatex:
              '\\begin{$environment}ab&cd\\\\ef&gh'
              '\\end{$environment}',
        );
        await _pumpField(tester, controller);
        final matrix = _matrix(controller);
        // Caret in the middle of cell 0: a plain arrow would stay in the cell.
        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 1,
          ),
        );
        await tester.pump();
        check(_caretCell(controller).cellIndex).equals(0);

        await _press(
          tester,
          LogicalKeyboardKey.arrowRight,
          modifier: LogicalKeyboardKey.controlLeft,
        );
        check(_caretCell(controller).cellIndex).equals(1);
        check(controller.selection.extent.offset).equals(0);

        await _press(
          tester,
          LogicalKeyboardKey.arrowLeft,
          modifier: LogicalKeyboardKey.controlLeft,
        );
        check(_caretCell(controller).cellIndex).equals(0);
        check(controller.selection.extent.offset).equals(0);
      });
    }

    testWidgets('Tab still jumps to the next empty placeholder', (
      tester,
    ) async {
      final controller = MathEditingController(
        initialLatex: r'\begin{pmatrix}a&b\\&\end{pmatrix}',
      );
      await _pumpField(tester, controller);
      final matrix = _matrix(controller);
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();

      // Cell 1 is filled; Tab skips it for the empty cell 2.
      await _press(tester, LogicalKeyboardKey.tab);
      check(_caretCell(controller).cellIndex).equals(2);

      // The dedicated cell binding is free to enter any cell.
      await _press(
        tester,
        LogicalKeyboardKey.arrowRight,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      check(_caretCell(controller).cellIndex).equals(3);
    });
  });
}
