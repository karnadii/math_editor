/// Regressions(keyboard
/// side), 13, 14 and the inverse-trig key labels.
///
/// Widget cases drive a real [MathField] through hardware key events and
/// hosted virtual-key taps; the cut cases gate the clipboard future so the
/// selection can change while a cut write is in flight.
library;

import 'dart:async' show Completer;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy, MathPosition, MathSelection;

MathPosition _at(int offset) => MathPosition(offset: offset);

/// A clipboard whose write completes only when the test opens the gate.
final class _GatedClipboard extends MathClipboard {
  final Completer<void> gate = Completer<void>();

  String? _text;

  String? get text => _text;

  @override
  String? read() => _text;

  @override
  void write(String text) => _text = text;

  @override
  void clear() => _text = null;

  @override
  Future<void> setPlainText(String text) async {
    _text = text;
    await gate.future;
  }

  @override
  Future<String?> getPlainText() async => _text;
}

Future<void> _typeKeys(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: character);
    await tester.pump();
  }
}

Future<MathEditingController> _pumpCalculatorField(
  WidgetTester tester, {
  bool hostedKeyboard = false,
}) async {
  final controller = MathEditingController(
    constructPolicy: MathConstructPolicy.calculator,
  );
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            constructPolicy: MathConstructPolicy.calculator,
            keyboardType: hostedKeyboard
                ? MathKeyboardType.custom
                : MathKeyboardType.system,
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  if (hostedKeyboard) await tester.pump(const Duration(milliseconds: 300));
  return controller;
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

MathKeyConfig _keyById(String id) {
  MathKeyConfig? found;
  void visit(MathKeyConfig key) {
    if (found != null) return;
    if (key.id == id) {
      found = key;
      return;
    }
    for (final alternate in key.alternates) {
      visit(alternate);
    }
  }

  for (final tab in redesignedStandardLayout.tabs) {
    for (final key in tab.rows.expand((row) => row)) {
      visit(key);
    }
  }
  return found!;
}

void main() {
  group('item 1: cut captures its selection before the clipboard write', () {
    test('a selection changed during the write is not deleted', () async {
      final controller = MathEditingController(initialLatex: 'abc');
      final clipboard = _GatedClipboard();
      controller.selection = MathSelection(base: _at(0), extent: _at(1));

      final cut = controller.cutSelection(clipboard: clipboard);
      controller.selection = MathSelection(base: _at(2), extent: _at(3));
      clipboard.gate.complete();
      await cut;

      check(clipboard.text).equals('a');
      check(controller.latex).equals('abc');
      check(controller.selection.base).equals(_at(2));
      check(controller.selection.extent).equals(_at(3));
    });

    test('a caret collapsed during the write cancels the deletion', () async {
      final controller = MathEditingController(initialLatex: 'abc');
      final clipboard = _GatedClipboard();
      controller.selection = MathSelection(base: _at(0), extent: _at(1));

      final cut = controller.cutSelection(clipboard: clipboard);
      controller.selection = MathSelection.collapsed(_at(2));
      clipboard.gate.complete();
      await cut;

      check(clipboard.text).equals('a');
      check(controller.latex).equals('abc');
    });

    test('disposing during the write cancels the deletion', () async {
      final controller = MathEditingController(initialLatex: 'abc');
      final clipboard = _GatedClipboard();
      controller.selection = MathSelection(base: _at(0), extent: _at(1));

      final cut = controller.cutSelection(clipboard: clipboard);
      controller.dispose();
      clipboard.gate.complete();
      await cut;

      check(clipboard.text).equals('a');
      check(controller.latex).equals('abc');
    });
  });

  group('item 2: an explicit opener or script reuses the typed function', () {
    testWidgets('sin(0)+1 typed character by character under calculator', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'sin(0)+1');
      check(controller.latex).equals(r'\sin\left(0\right)+1');
    });

    testWidgets('sin(x)+cos(y) keeps each argument in its own pair', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'sin(x)+cos(y)');
      check(controller.latex).equals(r'\sin\left(x\right)+\cos\left(y\right)');
    });

    testWidgets('mod(7,3) opens exactly one argument pair', (tester) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'mod(7,3)');
      check(controller.latex).equals(r'\operatorname{mod}\left(7,3\right)');
    });

    testWidgets('sin^2(x) scripts the function, not its argument', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'sin^2(x)');
      check(controller.latex).equals(r'\sin^2\left(x\right)');
    });

    testWidgets('sin^2 keeps the script intent before an operator', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'sin^2+1');
      check(controller.latex).equals(r'\sin^2+1');
    });

    testWidgets('log_2(8) subscripts the function before its argument', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(tester);
      await _typeKeys(tester, 'log_2(8)');
      check(controller.latex).equals(r'\log_2\left(8\right)');
    });
  });

  group('square is atomic, placeholder base when empty', () {
    testWidgets('square after x is one undo group and leaves the exponent', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );
      await _typeKeys(tester, 'x');
      final depth = controller.undoDepth;

      await _tapKey(tester, '123.square');

      check(controller.latex).equals(r'x^2');
      check(controller.undoDepth).equals(depth + 1);
      controller.undo();
      check(controller.latex).equals('x');
      controller.redo();
      check(controller.latex).equals(r'x^2');

      await _typeKeys(tester, '+1');
      check(controller.latex).equals(r'x^2+1');
    });

    testWidgets('square groups an already powered term', (tester) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );
      await _typeKeys(tester, 'x^3');

      await _tapKey(tester, '123.square');

      check(controller.latex).equals(r'\left(x^3\right)^2');
      await _typeKeys(tester, '+1');
      check(controller.latex).equals(r'\left(x^3\right)^2+1');
    });

    testWidgets('square on an empty field inserts a placeholder base', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );

      await _tapKey(tester, '123.square');

      // An editable empty base squared, caret inside the base — never a
      // bare stray `2` — as exactly one undo step.
      check(controller.latex).equals(r'\left(\right)^2');
      check(controller.undoDepth).equals(1);
      check(controller.selection.extent.slotPath).isNotEmpty;
      check(controller.selection.extent.offset).equals(0);

      controller.undo();
      await tester.pump();
      check(controller.latex).equals('');
      controller.redo();
      await tester.pump();
      check(controller.latex).equals(r'\left(\right)^2');

      await _typeKeys(tester, 'x+1');
      check(controller.latex).equals(r'\left(x+1\right)^2');
    });

    testWidgets('square after an operator squares a placeholder base', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );
      await _typeKeys(tester, 'x+');
      final depth = controller.undoDepth;

      await _tapKey(tester, '123.square');

      check(controller.latex).equals(r'x+\left(\right)^2');
      check(controller.undoDepth).equals(depth + 1);
      check(controller.selection.extent.slotPath).isNotEmpty;
      check(controller.selection.extent.offset).equals(0);

      controller.undo();
      await tester.pump();
      check(controller.latex).equals('x+');
      controller.redo();
      await tester.pump();
      check(controller.latex).equals(r'x+\left(\right)^2');

      await _typeKeys(tester, 'y');
      check(controller.latex).equals(r'x+\left(y\right)^2');
    });

    testWidgets('square wraps a selection instead of deleting it', (
      tester,
    ) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );
      await _typeKeys(tester, 'xy');
      controller.selection = MathSelection(base: _at(0), extent: _at(1));
      await tester.pump();

      await _tapKey(tester, '123.square');

      check(controller.latex).equals(r'\left(x\right)^2y');
    });
  });

  // Calculator typing aligns with existing plain paste. A letter
  // after a plain numeric (or parenthesised) script token leaves the
  // script, exactly as paste terminates the token there; explicit
  // grouping and digit runs are preserved.
  group('calculator typing aligns with plain paste', () {
    for (final (typed, expected) in const <(String, String)>[
      ('x^12y', r'x^{12}y'),
      ('x^2y', r'x^2y'),
      ('e^2x', r'e^2x'),
      ('x^0.5y', r'x^{0.5}y'),
      ('x^(2y)', r'x^{\left(2y\right)}'),
      ('x^(2y)z', r'x^{\left(2y\right)}z'),
      ('x_12y', r'x_{12}y'),
      ('x^23', r'x^{23}'),
      ('x^2(x+1)', r'x^2\left(x+1\right)'),
      ('x^2y^3', r'x^2y^3'),
    ]) {
      testWidgets('$typed types as $expected', (tester) async {
        final controller = await _pumpCalculatorField(tester);
        await _typeKeys(tester, typed);
        check(controller.latex).equals(expected);
      });
    }
  });

  group('item 12 (keyboard side): the degree key inserts canonical degree', () {
    testWidgets('degree after 90 inserts \\degree', (tester) async {
      final controller = await _pumpCalculatorField(
        tester,
        hostedKeyboard: true,
      );
      await _typeKeys(tester, '90');

      await _tapAlternate(tester, '123.pi', 1);

      check(controller.latex).equals(r'90\degree');
    });
  });

  test('item 13: the unit-fraction template previews what it builds', () {
    final controller = MathEditingController();
    final template = MathTemplateCatalog.standard.byId('unit-fraction');

    check(template).isNotNull();
    check(MathTemplateCatalog.standard.byId('mixed-number')).equals(template);
    check(template!.label).equals('Unit fraction');
    check(template.previewLatex).equals(r'\frac{1}{\blacksquare}');

    check(controller.insertTemplate(template)).isTrue;
    check(controller.latex).equals(r'\frac{1}{}');
    controller.insertSymbol('2');
    check(
      controller.latex,
      because: 'the caret enters the denominator',
    ).equals(r'\frac{1}{2}');
  });

  group('item 14: decimal comma checks both sides of the run', () {
    test('a comma before an existing point stays a comma', () {
      final controller = MathEditingController(
        initialLatex: '12.34',
        constructPolicy: const MathConstructPolicy(acceptDecimalComma: true),
      );
      controller.selection = MathSelection.collapsed(_at(1));

      controller.typeCharacter(',');

      check(controller.latex).equals('1,2.34');
    });

    test('a comma in an integer run still becomes the decimal point', () {
      final controller = MathEditingController(
        initialLatex: '12',
        constructPolicy: const MathConstructPolicy(acceptDecimalComma: true),
      );
      controller.selection = MathSelection.collapsed(_at(2));

      controller.typeCharacter(',');

      check(controller.latex).equals('12.');
    });
  });

  test('inverse trig keys show arcsin, arccos and arctan faces', () {
    check(_keyById('arcsin').face).equals(const LatexFace(r'\arcsin'));
    check(_keyById('arccos').face).equals(const LatexFace(r'\arccos'));
    check(_keyById('arctan').face).equals(const LatexFace(r'\arctan'));
  });
}
