/// Gboard Backspace arrives through
/// `updateEditingValue` as a pure deletion, not a hardware Backspace key.
/// `MathTextInputBridge` called `smartBackspace()` directly and bypassed
/// `CommandModeController.handleBackspace()`, so pressing Backspace while
/// typing `\frac` wiped out the entire buffer instead of deleting `c`.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show findCommandBuffer;

TextEditingValue _value(String text, {TextRange composing = TextRange.empty}) =>
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: composing,
    );

Future<void> _pumpSystemField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<String> _typeSystem(WidgetTester tester, String text) async {
  var mirror = tester.testTextInput.editingState?['text'] as String? ?? '';
  for (final ch in text.split('')) {
    mirror += ch;
    tester.testTextInput.updateEditingValue(_value(mirror));
    await tester.pump();
    mirror = tester.testTextInput.editingState?['text'] as String? ?? mirror;
  }
  return mirror;
}

Future<String> _backspaceSystem(
  WidgetTester tester, {
  TextRange? composing,
}) async {
  final mirror = tester.testTextInput.editingState?['text'] as String? ?? '';
  final next = mirror.substring(0, mirror.length - 1);
  tester.testTextInput.updateEditingValue(
    _value(
      next,
      composing: composing == null
          ? TextRange.empty
          : TextRange(start: 0, end: next.length),
    ),
  );
  await tester.pump();
  return tester.testTextInput.editingState?['text'] as String? ?? '';
}

void main() {
  testWidgets(
    'Gboard Backspace during \\frac deletes one buffer letter at a time',
    (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);
      await _typeSystem(tester, r'\frac');
      check(findCommandBuffer(controller.value)?.buffer).equals('frac');

      await _backspaceSystem(tester);
      check(findCommandBuffer(controller.value)?.buffer).equals('fra');

      await _backspaceSystem(tester);
      check(findCommandBuffer(controller.value)?.buffer).equals('fr');

      await _backspaceSystem(tester);
      check(findCommandBuffer(controller.value)?.buffer).equals('f');

      await _backspaceSystem(tester);
      check(findCommandBuffer(controller.value)?.buffer).equals('');

      await _backspaceSystem(tester);
      check(findCommandBuffer(controller.value)).isNull;
      check(controller.latex).equals('');
    },
  );

  testWidgets('Gboard Backspace keeps preceding math while trimming a buffer', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpSystemField(tester, controller);
    await _typeSystem(tester, r'x+\frac');
    check(findCommandBuffer(controller.value)?.buffer).equals('frac');

    await _backspaceSystem(tester);
    check(findCommandBuffer(controller.value)?.buffer).equals('fra');
    check(controller.document.root.length).equals(3);
  });

  testWidgets('composing Gboard Backspace trims the active command buffer', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpSystemField(tester, controller);
    await _typeSystem(tester, r'\frac');

    await _backspaceSystem(
      tester,
      composing: const TextRange(start: 0, end: 1),
    );
    check(findCommandBuffer(controller.value)?.buffer).equals('fra');
  });

  testWidgets(
    'Gboard Backspace outside command mode still uses smartBackspace',
    (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);
      await _typeSystem(tester, r'\frac{');
      check(controller.latex).equals(r'\frac{}{}');

      await _backspaceSystem(tester);
      check(controller.latex).equals('');
    },
  );
}
