import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  MathClipboard? clipboard,
}) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focusNode,
          clipboard: clipboard,
        ),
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
  String? character,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('typing `/` through a real key wraps the preceding term', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await _pumpField(tester, controller);

    await _press(tester, LogicalKeyboardKey.slash);

    check(controller.latex).equals(r'\frac{ab}{}');
  });

  testWidgets('typing `^` and `_` through real keys creates scripts', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    await _pumpField(tester, controller);

    // The shifted key's grapheme is supplied explicitly: hardware input now
    // reads KeyEvent.character, which the test framework does not derive from
    // the modifier state.
    await _press(
      tester,
      LogicalKeyboardKey.digit6,
      shift: true,
      character: '^',
    );
    check(controller.latex).equals(r'x^{}');

    await _press(tester, LogicalKeyboardKey.digit2);
    check(controller.latex).equals('x^2');

    await _press(tester, LogicalKeyboardKey.minus, shift: true, character: '_');
    check(controller.latex).equals(r'x^{2_{}}');
  });

  testWidgets('typing `(` through a real key inserts a delimiter pair', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _press(
      tester,
      LogicalKeyboardKey.digit9,
      shift: true,
      character: '(',
    );

    check(controller.latex).contains(r'\left(');
    check(controller.latex).contains(r'\right)');
  });

  testWidgets('Backspace through a real key deletes the previous node', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await _pumpField(tester, controller);

    await _press(tester, LogicalKeyboardKey.backspace);

    check(controller.latex).equals('a');
  });

  testWidgets('Delete through a real key removes the next node', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await _pumpField(tester, controller);
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();

    await _press(tester, LogicalKeyboardKey.delete);

    check(controller.latex).equals('b');
  });

  testWidgets('Ctrl+V through a real key uses the invalid-paste fallback', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard(initialText: r'\invalid{');
    final controller = MathEditingController();
    await _pumpField(tester, controller, clipboard: clipboard);

    await _press(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.control,
    );
    await tester.pump();
    await tester.pump();

    check(controller.latex).contains(r'\text{');
  });
}
