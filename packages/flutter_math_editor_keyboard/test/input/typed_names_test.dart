/// Deferred typed names through real key events and virtual-key taps.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'raw_latex_test_support.dart'
    show doubleTapRaw, firstRaw, pressKey, pumpRawField, sourceOf;

import 'package:math_editor_core/editor_internals.dart' show findCommandBuffer;
import 'package:math_editor_core/math_editor_core.dart'
    show
        FunctionNode,
        RawLatexNode,
        MathSymbolCategory,
        MathPosition,
        MathSymbolDefinition,
        MathSymbolRegistry,
        SymbolKind,
        SymbolNode,
        TextNode;

import '../support/keyboard_pages.dart';

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  bool hostedKeyboard = false,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  final field = MathField(
    controller: controller,
    focusNode: focus,
    keyboardType: hostedKeyboard
        ? MathKeyboardType.custom
        : MathKeyboardType.system,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: hostedKeyboard
          ? MathKeyboardViewInsets(child: Scaffold(body: field))
          : Scaffold(body: field),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  if (hostedKeyboard) {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _typeCharacter(
  WidgetTester tester,
  String character, {
  LogicalKeyboardKey? key,
}) async {
  await tester.sendKeyEvent(
    key ?? LogicalKeyboardKey.keyA,
    character: character,
  );
  await tester.pump();
}

Future<void> _typeText(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    await _typeCharacter(tester, character);
  }
}

Future<void> _pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey<String>('math-key-$id')));
  await tester.pump();
}

void main() {
  testWidgets('hardware names convert at space and undo restores letters', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'sin');
    check(controller.latex).equals('sin');
    await _pressKey(tester, LogicalKeyboardKey.space);
    check(controller.latex).equals(r'\sin');
    check(controller.document.root.children.single).isA<FunctionNode>();

    controller.undo();
    await tester.pump();
    check(controller.latex).equals('sin');
    check(controller.document.root.length).equals(3);
  });

  testWidgets('proper prefixes stay open until a boundary', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'sin');
    check(controller.latex).equals('sin');
    await _typeText(tester, 'h');
    check(controller.latex).equals('sinh');
    await _pressKey(tester, LogicalKeyboardKey.space);
    check(controller.latex).equals(r'\sinh');
  });

  testWidgets('longest whole-run names avoid the known traps', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    for (final entry in const <String, String>{
      'sinh': r'\sinh',
      'epsilon': r'\epsilon',
      'psi': r'\psi',
      'eta': r'\eta',
      'theta': r'\theta',
      'arcsin': r'\arcsin',
    }.entries) {
      controller.clear();
      await tester.pump();
      await _typeText(tester, entry.key);
      await _pressKey(tester, LogicalKeyboardKey.space);
      check(controller.latex, because: entry.key).equals(entry.value);
    }
  });

  testWidgets('parenthesis, script and operator boundaries convert first', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'sin');
    await _typeCharacter(tester, '(', key: LogicalKeyboardKey.digit9);
    check(controller.latex).equals(r'\sin\left(\right)');

    controller.clear();
    await tester.pump();
    await _typeText(tester, 'theta');
    await _typeCharacter(tester, '^', key: LogicalKeyboardKey.digit6);
    check(controller.latex).equals(r'\theta^{}');

    controller.clear();
    await tester.pump();
    await _typeText(tester, 'pi');
    await _typeCharacter(tester, '+');
    check(controller.latex).equals(r'\pi+');
  });

  testWidgets('sqrt materializes its radical template', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'sqrt');
    await _pressKey(tester, LogicalKeyboardKey.space);
    check(controller.latex).equals(r'\sqrt{}');
    check(controller.selection.extent.offset).equals(0);
  });

  testWidgets('caret exit commits the run', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'theta');
    await _pressKey(tester, LogicalKeyboardKey.arrowRight);
    check(controller.latex).equals(r'\theta');
  });

  testWidgets('pointer caret exit commits the run', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'sin');
    check(controller.latex).equals('sin');

    // A tap before the first letter moves the caret out of the pending run.
    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    final firstCaret = box.hitMap.caretRect(MathPosition(offset: 0));
    await tester.tapAt(box.localToGlobal(firstCaret.center));
    await tester.pump();
    check(controller.latex).equals(r'\sin');

    await _typeCharacter(tester, '2', key: LogicalKeyboardKey.digit2);
    check(controller.latex).equals(r'2\sin');
  });

  testWidgets('abc virtual keys match the hardware rule', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller, hostedKeyboard: true);
    await showPage(tester, 'abc', settles: false);
    await tester.pump();

    await _tapKey(tester, 'abc.s');
    await _tapKey(tester, 'abc.i');
    await _tapKey(tester, 'abc.n');
    check(controller.latex).equals('sin');
    await _tapKey(tester, 'abc.lparen');
    check(controller.latex).equals(r'\sin\left(\right)');
    check(controller.document.root.children.first).isA<FunctionNode>();

    controller.undo();
    await tester.pump();
    check(controller.latex).equals('sin');
  });

  testWidgets('text mode keeps literal letters', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    controller.insertTextNode();
    await tester.pump();
    controller.typeTextAware('s');
    controller.typeTextAware('i');
    controller.typeTextAware('n');
    await tester.pump();
    controller.commitTypedName();
    await tester.pump();

    check(controller.latex).equals(r'\text{sin}');
    check(controller.document.root.children.single).isA<TextNode>();
  });

  testWidgets('command mode never runs typed-name conversion', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeCharacter(tester, r'\', key: LogicalKeyboardKey.backslash);
    await _typeText(tester, 'theta');
    await tester.pump();

    check(findCommandBuffer(controller.value)?.buffer).equals('theta');
    check(controller.document.root.children.whereType<FunctionNode>()).isEmpty;
  });

  testWidgets('raw source mode keeps literal letters', (tester) async {
    final controller = MathEditingController(initialLatex: r'\mathbb{R}');
    await pumpRawField(tester, controller);
    final RawLatexNode raw = firstRaw(controller);
    await doubleTapRaw(tester, raw);

    for (final character in 'sin'.split('')) {
      await pressKey(tester, LogicalKeyboardKey.keyA, character: character);
    }
    await tester.pump();

    check(sourceOf(controller, raw.id)).contains('sin');
    check(controller.document.root.children.whereType<FunctionNode>()).isEmpty;
  });

  testWidgets('host registry extension reaches typed input', (tester) async {
    final controller = MathEditingController(
      symbolRegistry: MathSymbolRegistry.standard.extend(<MathSymbolDefinition>[
        MathSymbolDefinition(
          canonicalLatex: r'\foo',
          kind: SymbolKind.variable,
          category: MathSymbolCategory.function,
          spokenKey: 'foo',
          typedNames: <String>['foo'],
        ),
      ]),
    );
    await _pumpField(tester, controller);

    await _typeText(tester, 'foo');
    await _pressKey(tester, LogicalKeyboardKey.space);
    check(controller.latex).equals(r'\operatorname{foo}');
    check(controller.document.root.children.single).isA<FunctionNode>();
  });

  testWidgets('unknown names stay letters and do not create a third path', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _typeText(tester, 'notaname');
    await _pressKey(tester, LogicalKeyboardKey.space);
    check(controller.latex).equals('notaname');
    for (final child in controller.document.root.children) {
      check(child).isA<SymbolNode>();
    }
  });
}
