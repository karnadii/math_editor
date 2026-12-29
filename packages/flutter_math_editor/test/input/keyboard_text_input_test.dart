/// The text side of a hosted keyboard: following the caret into text, editing
/// a `\text{}` body and LaTeX source as plain text, and leaving again.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show TraversalDirection;
import 'package:flutter_math_editor/editor_internals.dart'
    show
        ControllerTextInput,
        MathFieldState,
        MathKeyboardInputMode,
        MathKeyboardTextInput;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy, MathPosition, MathSelection, RawLatexNode;

import 'raw_latex_test_support.dart' show doubleTapRaw;

Future<(MathEditingController, MathKeyboardInput, MathKeyboardTextInput)> _pump(
  WidgetTester tester, {
  String latex = '',
  MathConstructPolicy? policy,
  bool readOnly = false,
}) async {
  final controller = MathEditingController(initialLatex: latex);
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          autofocus: true,
          readOnly: readOnly,
          constructPolicy: policy,
        ),
      ),
    ),
  );
  await tester.pump();
  final input = tester
      .state<MathFieldState>(find.byType(MathField))
      .keyboardInput;
  return (controller, input, input as MathKeyboardTextInput);
}

void _moveToEnd(MathEditingController controller) {
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: const [],
      offset: controller.document.root.children.length,
    ),
  );
}

TextEditingValue _value(String text, [int? base, int? extent]) =>
    TextEditingValue(
      text: text,
      selection: TextSelection(
        baseOffset: base ?? text.length,
        extentOffset: extent ?? base ?? text.length,
      ),
    );

void main() {
  testWidgets('the mode follows the caret into and out of text', (
    tester,
  ) async {
    final (controller, input, text) = await _pump(tester, latex: 'x');
    _moveToEnd(controller);
    final seen = <MathKeyboardInputMode>[];
    text.inputMode.addListener(() => seen.add(text.inputMode.value));
    check(text.inputMode.value).equals(MathKeyboardInputMode.math);

    text.enterText();
    text.updateTextEditingValue(_value('if'));
    check(controller.latex).equals(r'x\text{if}');
    controller.moveCursor(TraversalDirection.right);
    controller.moveCursor(TraversalDirection.left);
    input.move(TraversalDirection.right);
    check(seen).deepEquals(<MathKeyboardInputMode>[
      MathKeyboardInputMode.text,
      MathKeyboardInputMode.math,
      MathKeyboardInputMode.text,
      MathKeyboardInputMode.math,
    ]);
  });

  testWidgets('an open command buffer is its own mode', (tester) async {
    final (_, input, text) = await _pump(tester);
    input.beginCommand();
    check(text.inputMode.value).equals(MathKeyboardInputMode.command);
    input.typeCharacter('a');
    check(text.inputMode.value).equals(MathKeyboardInputMode.command);
    input.submit();
    check(text.inputMode.value).equals(MathKeyboardInputMode.math);
  });

  testWidgets('text edits replace, delete and move the caret', (tester) async {
    final (controller, _, text) = await _pump(tester);
    text.enterText();
    text.updateTextEditingValue(_value('helo'));
    text.updateTextEditingValue(_value('hello', 4));
    check(controller.latex).equals(r'\text{hello}');
    check(text.textEditingValue).equals(_value('hello', 4));
    text.updateTextEditingValue(_value('hello', 0, 5));
    check(text.textEditingValue.selection.textInside('hello')).equals('hello');
    text.updateTextEditingValue(_value('bye'));
    check(controller.latex).equals(r'\text{bye}');
  });

  testWidgets('the caret lands where asked in a run of equal letters', (
    tester,
  ) async {
    final (_, _, text) = await _pump(tester);
    text.enterText();
    text.updateTextEditingValue(_value('aaaa', 1));
    text.updateTextEditingValue(_value('aaaaa', 2));
    check(text.textEditingValue).equals(_value('aaaaa', 2));
  });

  testWidgets('braces and backslashes are literal, and undo brings text back', (
    tester,
  ) async {
    final (controller, _, text) = await _pump(tester);
    text.enterText();
    for (final value in <String>['a', 'a}', r'a}\', r'a}\b']) {
      text.updateTextEditingValue(_value(value));
    }
    check(text.inputMode.value).equals(MathKeyboardInputMode.text);
    check(text.textEditingValue.text).equals(r'a}\b');
    check(MathEditingController(initialLatex: controller.latex).latex)
        .equals(controller.latex);
  });

  testWidgets('composed and accented text is typed for real', (tester) async {
    final (controller, _, text) = await _pump(tester);
    text.enterText();
    for (final value in <String>['ㅎ', '하', '한', '한ㄱ', '한그', '한글']) {
      text.updateTextEditingValue(
        _value(value).copyWith(
          composing: TextRange(start: value.length - 1, end: value.length),
        ),
      );
      check(text.textEditingValue.text).equals(value);
    }
    check(controller.latex).equals(r'\text{한글}');
  });

  testWidgets('leaving an empty text body leaves nothing behind', (
    tester,
  ) async {
    final (controller, _, text) = await _pump(tester, latex: 'x+y');
    _moveToEnd(controller);
    text.enterText();
    check(text.inputMode.value).equals(MathKeyboardInputMode.text);
    text.leaveText();
    check(controller.latex).equals('x+y');
    check(text.inputMode.value).equals(MathKeyboardInputMode.math);
  });

  testWidgets('leaving from the middle of a word goes past the word', (
    tester,
  ) async {
    final (controller, input, text) = await _pump(tester);
    text.enterText();
    text.updateTextEditingValue(_value('if ', 1));
    text.leaveText();
    input.typeCharacter('x');
    check(controller.latex).equals(r'\text{if\ }x');
  });

  testWidgets('LaTeX source is edited as text and committed on leaving', (
    tester,
  ) async {
    final (controller, _, text) = await _pump(tester, latex: r'\mathbb{R}');
    await doubleTapRaw(
      tester,
      controller.document.root.children.whereType<RawLatexNode>().first,
    );
    check(text.inputMode.value).equals(MathKeyboardInputMode.latexSource);
    final source = text.textEditingValue.text;
    check(source).equals(r'\mathbb{R}');
    text.updateTextEditingValue(_value('y'));
    text.leaveText();
    check(text.inputMode.value).equals(MathKeyboardInputMode.math);
    check(controller.latex).equals('y');
  });

  testWidgets('read-only fields and text-free policies offer no text', (
    tester,
  ) async {
    final (_, _, readOnly) = await _pump(tester, readOnly: true);
    check(readOnly.canEnterText).isFalse;
    readOnly.enterText();
    check(readOnly.inputMode.value).equals(MathKeyboardInputMode.math);
  });

  test('a bare controller offers the same text side', () {
    final controller = MathEditingController();
    final text = ControllerTextInput(controller);
    text.enterText();
    text.updateTextEditingValue(_value('so'));
    check(controller.latex).equals(r'\text{so}');
    check(text.inputMode.value).equals(MathKeyboardInputMode.text);
    text.leaveText();
    check(text.inputMode.value).equals(MathKeyboardInputMode.math);
    text.dispose();
    controller.dispose();
  });
}
