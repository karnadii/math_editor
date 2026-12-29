/// Input semantics through every real input path.
///
/// Hardware keys, virtual-key taps, IME commits and matrix cells all reach the
/// same smart rules: script break-out, relation completion and interval
/// brackets.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        DelimiterNode,
        MathConstructPolicy,
        MathPosition,
        MathSelection,
        MatrixNode,
        ScriptNode,
        SlotSegment,
        SymbolNode,
        TextNode,
        mathDocumentFromLatex;

import 'raw_latex_test_support.dart'
    show doubleTapRaw, firstRaw, pressKey, pumpRawField, sourceOf;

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

Future<void> _pumpKeyboard(
  WidgetTester tester,
  MathEditingController controller,
) async {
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
}

/// One hardware key event carrying [character].
Future<void> _typeKey(WidgetTester tester, String character) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.keyA, character: character);
  await tester.pump();
}

Future<void> _typeKeys(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    await _typeKey(tester, character);
  }
}

Future<void> _typeVirtual(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey<String>('math-key-$id')));
  await tester.pump();
}

/// One soft-keyboard keystroke: append [character] to the platform mirror.
Future<void> _softType(WidgetTester tester, String character) async {
  final current = tester.testTextInput.editingState!['text']! as String;
  final next = current + character;
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    ),
  );
  await tester.pump();
}

ScriptNode _script(MathEditingController controller) =>
    controller.document.root.children.whereType<ScriptNode>().single;

/// Puts the caret at the end of the first superscript of the document.
Future<void> _caretAtSuperscriptEnd(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final script = _script(controller);
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(script.id, 0)],
      offset: script.superscript!.length,
    ),
  );
  await tester.pump();
}

/// Puts the caret at the end of the first delimiter body of the document.
Future<void> _caretAtDelimiterEnd(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final delimiter = controller.document.root.children
      .whereType<DelimiterNode>()
      .single;
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(delimiter.id, 0)],
      offset: delimiter.body.length,
    ),
  );
  await tester.pump();
}

MatrixNode _matrix(MathEditingController controller) =>
    controller.document.root.children.whereType<MatrixNode>().single;

void main() {
  group('hardware keyboard', () {
    testWidgets('an operator after a non-empty superscript steps out', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKeys(tester, 'x^2+1');

      check(controller.latex).equals('x^2+1');
      check(controller.document.root.children.length).equals(4);
      final script = _script(controller);
      check(script.superscript!.children.length).equals(1);
    });

    testWidgets('an empty exponent keeps the sign (10^-3)', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKeys(tester, '10^-3');

      check(controller.latex).equals('10^{-3}');
      check(_script(controller).superscript!.length).equals(2);
    });

    testWidgets('digits stay in the superscript by default (x^23)', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKeys(tester, 'x^23');

      check(_script(controller).superscript!.length).equals(2);
      check(controller.document.root.children.length).equals(2);
    });

    testWidgets('the digit option exits the superscript', (tester) async {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.all.copyWith(
          digitExitsSuperscript: true,
        ),
      );
      await _pumpField(tester, controller);

      await _typeKeys(tester, 'x^23');

      check(_script(controller).superscript!.length).equals(1);
      check(controller.document.root.children.last).isA<SymbolNode>();
      check((controller.document.root.children.last as SymbolNode).value)
          .equals('3');
    });

    for (final (typed, canonical) in const <(String, String)>[
      ('>=', r'\ge'),
      ('<=', r'\le'),
      // The canonical spelling of `\ne` in published LaTeX.
      ('!=', r'\neq'),
      ('->', r'\to'),
    ]) {
      testWidgets('$typed completes to $canonical as one undo step', (
        tester,
      ) async {
        final controller = MathEditingController();
        await _pumpField(tester, controller);

        await _typeKey(tester, typed.substring(0, 1));
        check(controller.undoDepth).equals(1);
        await _typeKey(tester, typed.substring(1));

        check(controller.latex).equals(canonical);
        check(controller.undoDepth).equals(1);
        controller.undo();
        await tester.pump();
        check(controller.latex).equals('');
      });
    }

    testWidgets('the tilde inserts its canonical relation', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKey(tester, '~');

      check(controller.latex).equals(r'\sim');
    });

    testWidgets('[a,b) closes with a typed round bracket', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKeys(tester, '[a,b)');

      final delimiter = controller.document.root.children
          .whereType<DelimiterNode>()
          .single;
      check(delimiter.left).equals('[');
      check(delimiter.right).equals(')');
      check(controller.latex).equals(r'\left[a,b\right)');
      check(
        mathDocumentFromLatex(controller.latex)
            .equalsIgnoringIds(controller.document),
      ).isTrue;
    });

    testWidgets('(a,b] closes with a typed square bracket', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKeys(tester, '(a,b]');

      final delimiter = controller.document.root.children
          .whereType<DelimiterNode>()
          .single;
      check(delimiter.left).equals('(');
      check(delimiter.right).equals(']');
      check(controller.latex).equals(r'\left(a,b\right]');
      check(
        mathDocumentFromLatex(controller.latex)
            .equalsIgnoringIds(controller.document),
      ).isTrue;
    });
  });

  group('virtual keyboard', () {
    testWidgets('the plus key breaks out of a superscript', (tester) async {
      final controller = MathEditingController(initialLatex: 'x^2');
      await _pumpKeyboard(tester, controller);
      await _caretAtSuperscriptEnd(tester, controller);

      await _typeVirtual(tester, '123.plus');

      check(controller.latex).equals('x^2+');
      check(controller.document.root.children.length).equals(3);
      check(_script(controller).superscript!.length).equals(1);
    });

    testWidgets('less-than then equals completes to \\le', (tester) async {
      final controller = MathEditingController();
      await _pumpKeyboard(tester, controller);

      // `<` is one slide down on `=`.
      final equals = tester.getCenter(
        find.byKey(const ValueKey<String>('math-key-123.equals')),
      );
      await tester.flingFrom(equals, const Offset(0, 24), 800);
      await tester.pump();
      check(controller.latex).equals('<');
      await _typeVirtual(tester, '123.equals');

      check(controller.latex).equals(r'\le');
    });

    testWidgets('the round-bracket key closes a [ body as an interval', (
      tester,
    ) async {
      final controller = MathEditingController(
        initialLatex: r'\left[a,b\right]',
      );
      await _pumpKeyboard(tester, controller);
      await _caretAtDelimiterEnd(tester, controller);

      await _typeVirtual(tester, '123.rparen');

      final delimiter = controller.document.root.children
          .whereType<DelimiterNode>()
          .single;
      check(delimiter.right).equals(')');
      check(controller.latex).equals(r'\left[a,b\right)');
    });
  });

  group('IME', () {
    testWidgets('a soft operator breaks out of a superscript', (tester) async {
      final controller = MathEditingController(initialLatex: 'x^2');
      await _pumpField(tester, controller);
      await _caretAtSuperscriptEnd(tester, controller);

      await _softType(tester, '+');

      check(controller.latex).equals('x^2+');
      check(controller.document.root.children.length).equals(3);
    });

    testWidgets('soft greater-than and equals complete to \\ge', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _softType(tester, '>');
      await _softType(tester, '=');

      check(controller.latex).equals(r'\ge');
    });

    testWidgets('a soft round bracket closes a [ body as an interval', (
      tester,
    ) async {
      final controller = MathEditingController(
        initialLatex: r'\left[a,b\right]',
      );
      await _pumpField(tester, controller);
      await _caretAtDelimiterEnd(tester, controller);

      await _softType(tester, ')');

      final delimiter = controller.document.root.children
          .whereType<DelimiterNode>()
          .single;
      check(delimiter.right).equals(')');
    });
  });

  group('mode exclusions', () {
    testWidgets('text mode keeps the literal characters', (tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      controller.insertTextNode();
      await tester.pump();
      controller.typeTextAware('>');
      controller.typeTextAware('=');
      await tester.pump();

      check(controller.latex).equals(r'\text{>=}');
      check(controller.document.root.children.single).isA<TextNode>();
    });

    testWidgets('raw source mode keeps the literal characters', (tester) async {
      final controller = MathEditingController(initialLatex: r'\mathbb{R}');
      await pumpRawField(tester, controller);
      final raw = firstRaw(controller);
      await doubleTapRaw(tester, raw);

      await pressKey(tester, LogicalKeyboardKey.keyA, character: '>');
      await pressKey(tester, LogicalKeyboardKey.keyA, character: '=');
      await tester.pump();

      check(sourceOf(controller, raw.id)).contains('>=');
      check(
        controller.document.root.children.whereType<SymbolNode>().where(
          (node) => node.value == r'\ge',
        ),
      ).isEmpty;
    });

    testWidgets('command mode disables completion for its commit key', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);

      await _typeKey(tester, '=');
      await _typeKey(tester, r'\');
      await _typeKey(tester, '>');

      final symbols = controller.document.root.children.whereType<SymbolNode>();
      check(symbols.where((node) => node.value == r'\ge')).isEmpty;
      check(symbols.map((node) => node.value).toList())
          .deepEquals(<String>['=', '>']);
    });
  });

  group('host policy', () {
    testWidgets('break-out can be disabled', (tester) async {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.all.copyWith(
          breakOutOfScript: false,
        ),
      );
      await _pumpField(tester, controller);

      await _typeKeys(tester, 'x^2+');

      check(controller.latex).equals('x^{2+}');
    });

    testWidgets('a letter after a numeric exponent stays when disabled', (
      tester,
    ) async {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.all.copyWith(
          breakOutOfScript: false,
        ),
      );
      await _pumpField(tester, controller);

      await _typeKeys(tester, 'x^2y');

      check(controller.latex).equals('x^{2y}');
    });

    testWidgets('relation completion can be disabled', (tester) async {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.all.copyWith(
          completeRelations: false,
        ),
      );
      await _pumpField(tester, controller);

      await _typeKeys(tester, '>=');

      check(controller.latex).equals('>=');
    });

    testWidgets('interval brackets can be disabled', (tester) async {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.all.copyWith(
          allowIntervalBrackets: false,
        ),
      );
      await _pumpField(tester, controller);

      await _typeKeys(tester, '[a)');

      final delimiter = controller.document.root.children
          .whereType<DelimiterNode>()
          .single;
      check(delimiter.right).equals(']');
      check(delimiter.body.children.last).isA<SymbolNode>();
    });
  });

  group('matrix cells', () {
    Future<MathEditingController> matrixField(WidgetTester tester) async {
      final controller = MathEditingController();
      await _pumpField(tester, controller);
      controller.insertMatrix('matrix', rows: 2, cols: 2);
      await tester.pump();
      return controller;
    }

    testWidgets('script break-out stays inside the cell', (tester) async {
      final controller = await matrixField(tester);

      await _typeKeys(tester, 'x^2+1');

      final cell = _matrix(controller).rows[0][0];
      check(cell.children.length).equals(4);
      final script = cell.children[1] as ScriptNode;
      check(script.superscript!.length).equals(1);
      check(controller.latex).contains(r'\begin{matrix}x^2+1&\\&\end{matrix}');
    });

    testWidgets('relation completion works in a cell', (tester) async {
      final controller = await matrixField(tester);

      await _typeKeys(tester, '>=');

      final cell = _matrix(controller).rows[0][0];
      final symbol = cell.children.single as SymbolNode;
      check(symbol.value).equals(r'\ge');
    });

    testWidgets('interval brackets work in a cell', (tester) async {
      final controller = await matrixField(tester);

      await _typeKeys(tester, '[a,b)');

      final cell = _matrix(controller).rows[0][0];
      final delimiter = cell.children.single as DelimiterNode;
      check(delimiter.left).equals('[');
      check(delimiter.right).equals(')');
    });
  });
}
