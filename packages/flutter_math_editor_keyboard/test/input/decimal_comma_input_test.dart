/// Opt-in hardware comma acceptance through a real `MathField`.
///
/// With [MathConstructPolicy.acceptDecimalComma] enabled a typed comma becomes
/// the canonical decimal point after a digit, but stays a comma in function
/// argument lists, coordinate parentheses, matrix cells and text bodies.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        MathConstructPolicy,
        MathPosition,
        MathSelection,
        MatrixNode,
        SlotSegment,
        TextNode;

Future<void> _pumpField(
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

/// Sends one real hardware key carrying [character].
Future<void> _typeKey(WidgetTester tester, String character) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: character);
  await tester.pump();
}

Future<void> _typeKeys(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    await _typeKey(tester, character);
  }
}

MathEditingController _controller({
  String? latex,
  bool acceptDecimalComma = true,
}) => MathEditingController(
  initialLatex: latex,
  constructPolicy: MathConstructPolicy.all.copyWith(
    acceptDecimalComma: acceptDecimalComma,
  ),
);

void main() {
  testWidgets('a comma after a digit becomes the decimal point', (
    tester,
  ) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    await _typeKeys(tester, '1,5');
    check(controller.latex).equals('1.5');
  });

  testWidgets('the policy is off by default', (tester) async {
    final controller = _controller(acceptDecimalComma: false);
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    await _typeKeys(tester, '1,5');
    check(controller.latex).equals('1,5');
  });

  testWidgets('a function argument keeps its comma', (tester) async {
    final controller = _controller(latex: r'\operatorname{mod}(1)');
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    controller.selection = MathSelection.collapsed(MathPosition(offset: 3));
    await tester.pump();
    await _typeKey(tester, ',');
    check(controller.latex).equals(r'\operatorname{mod}(1,)');
  });

  testWidgets('a parenthesised pair keeps its comma', (tester) async {
    final controller = _controller(latex: '(1)');
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    controller.selection = MathSelection.collapsed(MathPosition(offset: 2));
    await tester.pump();
    await _typeKey(tester, ',');
    check(controller.latex).equals('(1,)');
  });

  testWidgets('a matrix cell keeps its comma', (tester) async {
    final controller = _controller(latex: r'\begin{pmatrix}1\end{pmatrix}');
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    final matrix = controller.document.root.children.single as MatrixNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
        offset: 1,
      ),
    );
    await tester.pump();
    await _typeKey(tester, ',');
    check(controller.latex).equals(r'\begin{pmatrix}1,\end{pmatrix}');
  });

  testWidgets('a text body keeps its comma', (tester) async {
    final controller = _controller(latex: r'\text{1}');
    addTearDown(controller.dispose);
    await _pumpField(tester, controller);

    final text = controller.document.root.children.single as TextNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: <SlotSegment>[SlotSegment(text.id, 0)], offset: 1),
    );
    await tester.pump();
    await _typeKey(tester, ',');
    check(controller.latex).equals(r'\text{1,}');
  });

  testWidgets('the virtual comma key follows the same policy', (tester) async {
    final controller = _controller();
    addTearDown(controller.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await _typeKey(tester, '1');
    await tester.tap(find.byKey(const ValueKey<String>('math-key-123.comma')));
    await tester.pump();
    await _typeKey(tester, '5');
    check(controller.latex).equals('1.5');
  });
}
