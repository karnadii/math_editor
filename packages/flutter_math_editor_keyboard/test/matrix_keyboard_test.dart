/// Matrix grid editing through real virtual-keyboard key taps.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show MatrixEditing;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, MatrixNode, SlotSegment;

import 'support/keyboard_pages.dart';

Widget _keyboard(MathEditingController controller) => MaterialApp(
  home: Scaffold(body: MathKeyboard(controller: controller)),
);

/// The finder key now sits on a `KeyedSubtree`; the label lives on the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

MatrixNode _matrix(MathEditingController controller) =>
    controller.document.root.children.single as MatrixNode;

int _caretCell(MathEditingController controller) =>
    MatrixEditing.locate(controller.value)!.cellIndex;

Future<MathEditingController> _pumpCalculus(
  WidgetTester tester,
  String environment,
) async {
  final controller = MathEditingController(
    initialLatex: '\\begin{$environment}ab&cd\\\\ef&gh\\end{$environment}',
  );
  await tester.pumpWidget(_keyboard(controller));
  await showPage(tester, 'fx', settles: false);
  await tester.pump();
  final matrix = _matrix(controller);
  controller.selection = MathSelection.collapsed(
    MathPosition(slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)], offset: 1),
  );
  return controller;
}

/// Holds Tab and slides to previous (0) or next (1) cell.
Future<void> _chooseCellKey(WidgetTester tester, int index) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey<String>('math-key-fx.tab'))),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await gesture.moveTo(
    tester.getCenter(
      find.byKey(LayeredKeyboardWidgetKeys.alternateCell(index)),
    ),
  );
  await tester.pump();
  await gesture.up();
  await tester.pumpAndSettle();
}

void main() {
  for (final environment in const <String>['pmatrix', 'cases', 'aligned']) {
    testWidgets('$environment: virtual keys remove a row and a column', (
      tester,
    ) async {
      final controller = await _pumpCalculus(tester, environment);

      await tester.tap(_key('Remove row'));
      await tester.pump();
      check(_matrix(controller).rows.length).equals(1);
      check(controller.latex)
          .equals('\\begin{$environment}ef&gh\\end{$environment}');

      await tester.tap(_key('Remove column'));
      await tester.pump();
      check(_matrix(controller).rows.every((row) => row.length == 1)).isTrue;
      check(controller.latex)
          .equals('\\begin{$environment}gh\\end{$environment}');
    });

    testWidgets('$environment: virtual keys move between cells', (
      tester,
    ) async {
      final controller = await _pumpCalculus(tester, environment);
      check(_caretCell(controller)).equals(0);

      await _chooseCellKey(tester, 1);
      check(_caretCell(controller)).equals(1);
      check(controller.selection.extent.offset).equals(0);

      await _chooseCellKey(tester, 0);
      check(_caretCell(controller)).equals(0);
      check(controller.selection.extent.offset).equals(0);
    });
  }
}
