/// Real virtual-keyboard taps for the new `123` calculator and symbol
/// keys, including their alternates and the `→` beside `lim` on `f(x)`.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

Future<MathEditingController> _pumpHosted(WidgetTester tester) async {
  final controller = MathEditingController();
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
  // The hosted keyboard slides in over 250 ms and the caret keeps blinking.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return controller;
}

Future<void> _selectTab(WidgetTester tester, String tabId) async {
  await showPage(tester, tabId, settles: false);
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String keyId) async {
  await tester.tap(find.byKey(ValueKey<String>('math-key-$keyId')));
  await tester.pump();
}

Future<void> _tapAlternate(WidgetTester tester, String keyId, int index) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(ValueKey<String>('math-key-$keyId'))),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await gesture.moveTo(
    tester.getCenter(
      find.byKey(LayeredKeyboardWidgetKeys.alternateCell(index)),
    ),
  );
  await tester.pump();
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('123 bracket and calculator keys insert through real taps', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester);

    Future<void> expectTap(String keyId, String latex) async {
      await _tapKey(tester, keyId);
      check(controller.latex, because: keyId).equals(latex);
      controller.clear();
      await tester.pump();
    }

    await expectTap('123.lparen', r'\left(\right)');
    await expectTap('123.rparen', ')');
    await expectTap('123.x', 'x');
    await expectTap('123.y', 'y');
    await expectTap('123.comma', ',');
    await expectTap('123.pi', r'\pi');
    await expectTap('123.times', r'\times');
    await expectTap('123.equals', '=');
    await expectTap('123.sqrt', r'\sqrt{}');
    await expectTap('123.abs', r'\left|\right|');

    // `□²` needs a base to attach to.
    controller.typeCharacter('x');
    await tester.pump();
    await _tapKey(tester, '123.square');
    check(controller.latex).equals(r'x^2');
    controller.clear();

    controller.typeCharacter('x');
    await tester.pump();
    await _tapKey(tester, '123.power');
    check(controller.latex).equals(r'x^{}');
    await _tapKey(tester, '123.digit-2');
    check(controller.latex).equals(r'x^2');
    controller.clear();
    await tester.pump();
  });

  testWidgets('123 alternates insert brackets, braces and relations', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester);

    Future<void> expectAlternate(String keyId, int index, String latex) async {
      await _tapAlternate(tester, keyId, index);
      check(controller.latex, because: '$keyId alternate $index').equals(latex);
      controller.clear();
      await tester.pump();
    }

    await expectAlternate('123.lparen', 0, r'\left[\right]');
    await expectAlternate('123.lparen', 1, r'\left\{\right\}');
    await expectAlternate('123.rparen', 0, ']');
    await expectAlternate('123.rparen', 1, r'\}');
    await expectAlternate('123.pi', 0, r'\infty');
    await expectAlternate('123.pi', 1, r'\degree');
    await expectAlternate('123.sqrt', 0, r'\sqrt[]{}');
    await expectAlternate('123.equals', 0, '<');
    await expectAlternate('123.equals', 1, '>');
    await expectAlternate('123.equals', 2, r'\le');
    await expectAlternate('123.equals', 3, r'\ge');
    await expectAlternate('123.equals', 4, r'\neq');
    await expectAlternate('123.equals', 5, r'\approx');
    await expectAlternate('123.plus', 0, r'\pm');
    await expectAlternate('123.comma', 0, ';');
    await expectAlternate('123.dot', 0, '!');
    await expectAlternate('123.times', 0, r'\cdot');

    controller.typeCharacter('x');
    await tester.pump();
    await _tapAlternate(tester, '123.power', 0);
    check(
      controller.latex,
      because: 'power alternate is subscript',
    ).equals(r'x_{}');
  });

  testWidgets('the arrow sits beside lim on f(x)', (tester) async {
    final controller = await _pumpHosted(tester);
    await _selectTab(tester, 'fx');

    await _tapKey(tester, 'fx.to');
    check(controller.latex).equals(r'\to');
    await _selectTab(tester, 'fx');
    await _tapKey(tester, 'fx.infinity');
    check(controller.latex).equals(r'\to\infty');
    controller.clear();
    await _selectTab(tester, 'fx');
    await _tapKey(tester, 'fx.limit');
    check(controller.latex).equals(r'\lim_{}');
  });

  testWidgets('real taps compose y=x^2 with the square key', (tester) async {
    final controller = await _pumpHosted(tester);

    await _tapKey(tester, '123.y');
    await _tapKey(tester, '123.equals');
    await _tapKey(tester, '123.x');
    await _tapKey(tester, '123.square');

    check(controller.latex).equals(r'y=x^2');
  });

  testWidgets(r'real taps compose \lim_{x\to0}', (tester) async {
    final controller = await _pumpHosted(tester);

    // f(x) returns to the digits after each function.
    await _selectTab(tester, 'fx');
    await _tapKey(tester, 'fx.limit');
    await _tapKey(tester, '123.x');
    await _selectTab(tester, 'fx');
    await _tapKey(tester, 'fx.to');
    await _tapKey(tester, '123.digit-0');

    check(controller.latex).equals(r'\lim_{x\to0}');
  });

  testWidgets('real taps compose the quadratic formula with pm', (
    tester,
  ) async {
    final controller = await _pumpHosted(tester);

    await _selectTab(tester, 'abc');
    await _tapKey(tester, 'abc.x');

    await _selectTab(tester, '123');
    await _tapKey(tester, '123.equals');
    await _tapKey(tester, '123.fraction');
    await _tapKey(tester, '123.minus');

    await _selectTab(tester, 'abc');
    await _tapKey(tester, 'abc.b');

    await _selectTab(tester, '123');
    await _tapAlternate(tester, '123.plus', 0);
    await _tapKey(tester, '123.sqrt');

    await _selectTab(tester, 'abc');
    await _tapKey(tester, 'abc.b');

    await _selectTab(tester, '123');
    await _tapKey(tester, '123.square');
    await _tapKey(tester, '123.minus');
    await _tapKey(tester, '123.digit-4');

    await _selectTab(tester, 'abc');
    await _tapKey(tester, 'abc.a');
    await _tapKey(tester, 'abc.c');

    await _selectTab(tester, '123');
    await _tapKey(tester, '123.right');
    await _tapKey(tester, '123.right');
    await _tapKey(tester, '123.digit-2');

    await _selectTab(tester, 'abc');
    await _tapKey(tester, 'abc.a');

    check(controller.latex).equals(r'x=\frac{-b\pm\sqrt{b^2-4ac}}{2a}');
  });
}
