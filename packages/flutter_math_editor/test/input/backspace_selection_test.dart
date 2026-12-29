/// Backspace on a *user-made* selection deletes it.
///
/// All actions are real key events or pointer gestures on `MathField`; the
/// controller is only read back to check the result.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focus),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump();
}

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

/// Double-taps the caret immediately before the first structure in the field.
Future<void> _doubleTapFirstStructure(WidgetTester tester) async {
  final root = _box(tester).hitMap.rootCaretRect;
  final point = _box(tester)
      .localToGlobal(Offset(root.left + 1, root.center.dy));
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('double-tap selects a fraction and Backspace deletes it', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await _pumpField(tester, controller);
    await _doubleTapFirstStructure(tester);

    check(controller.selectedLatex).equals(r'\frac{a}{b}');
    await _press(tester, LogicalKeyboardKey.backspace);

    check(controller.latex).equals('');
  });

  testWidgets('double-tap selects a sqrt and Backspace deletes it', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\sqrt{r}');
    await _pumpField(tester, controller);
    await _doubleTapFirstStructure(tester);

    check(controller.selectedLatex).equals(r'\sqrt{r}');
    await _press(tester, LogicalKeyboardKey.backspace);

    check(controller.latex).equals('');
  });

  testWidgets('select-all plus Backspace clears a single-structure document', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await _pumpField(tester, controller);

    await _press(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.selectedLatex).equals(r'\frac{a}{b}');
    await _press(tester, LogicalKeyboardKey.backspace);

    check(controller.latex).equals('');
  });

  testWidgets('a caret Backspace enters a slot, then deletes one atom', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await _pumpField(tester, controller);
    // The caret starts after the fraction: rule 1 enters its last slot.
    await _press(tester, LogicalKeyboardKey.backspace);
    check(controller.latex).equals(r'\frac{a}{b}');
    check(controller.selection.isCollapsed).isTrue;
    check(controller.selection.extent.slotPath.single.slotIndex).equals(1);

    await _press(tester, LogicalKeyboardKey.backspace);
    check(controller.latex).equals(r'\frac{a}{}');
  });
}
