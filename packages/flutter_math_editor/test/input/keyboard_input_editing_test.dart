/// What the text editing panel of a keyboard does to a formula, through a
/// field and through the defaults that every other `MathKeyboardInput` has.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show FocusNode, TraversalDirection;
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding, MathFieldState;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart' show RawLatexNode;

import 'raw_latex_test_support.dart' show doubleTapRaw;

/// A host's own input, which leaves the editing methods as they come.
final class _HostInput extends MathKeyboardInput {
  _HostInput(this.controller);

  @override
  final MathEditingController controller;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<(MathEditingController, MathKeyboardInput, InMemoryMathClipboard)>
_pumpField(
  WidgetTester tester, {
  String latex = '',
  bool readOnly = false,
  bool isPrivate = false,
}) async {
  final clipboard = InMemoryMathClipboard();
  final controller = MathEditingController(initialLatex: latex);
  final focus = FocusNode();
  addTearDown(controller.dispose);
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          autofocus: true,
          readOnly: readOnly,
          isPrivate: isPrivate,
          clipboard: clipboard,
        ),
      ),
    ),
  );
  await tester.pump();
  final state = tester.state<MathFieldState>(find.byType(MathField));
  return (controller, state.keyboardInput, clipboard);
}

void _checksEditing(
  String through,
  Future<(MathEditingController, MathKeyboardInput, InMemoryMathClipboard)>
  Function(WidgetTester tester, String latex)
  create,
) {
  group(through, () {
    testWidgets('goes to the start and the end, selecting on the way', (
      tester,
    ) async {
      final (controller, input, _) = await create(tester, r'a\frac{b}{c}d');
      input.moveToStart();
      check(controller.selection.extent.offset).equals(0);
      input.moveToEnd(extend: true);
      check(controller.selection.base.offset).equals(0);
      check(controller.selection.extent.offset).equals(3);
      input.moveToStart();
      check(controller.selection.isCollapsed).isTrue;
      check(controller.selection.extent.offset).equals(0);
      input.moveToEnd();
      check(controller.selection.extent.offset).equals(3);
    });

    testWidgets('selects all, copies, cuts and pastes', (tester) async {
      final (controller, input, clipboard) = await create(
        tester,
        r'\frac{1}{2}',
      );
      input.selectAll();
      check(controller.selectedLatex).equals(r'\frac{1}{2}');
      input.copy();
      await tester.pump();
      check(await clipboard.getPlainText()).equals(r'\frac{1}{2}');
      input.cut();
      await tester.pump();
      await tester.pump();
      check(controller.latex).isEmpty;
      input.paste();
      await tester.pump();
      await tester.pump();
      check(controller.latex).equals(r'\frac{1}{2}');
      controller.undo();
      check(controller.latex).isEmpty;
    });

    testWidgets('an empty clipboard and an empty selection change nothing', (
      tester,
    ) async {
      final (controller, input, clipboard) = await create(tester, 'x');
      input
        ..copy()
        ..cut()
        ..paste();
      await tester.pump();
      check(controller.latex).equals('x');
      check(await clipboard.getPlainText()).isNull;
    });

    testWidgets('a typed name becomes a function before the caret leaves', (
      tester,
    ) async {
      final (controller, input, _) = await create(tester, '');
      for (final letter in 'sin'.split('')) {
        input.typeCharacter(letter);
      }
      input.moveToStart();
      check(controller.latex).equals(r'\sin');
    });
  });
}

void main() {
  _checksEditing(
    'through a field',
    (tester, latex) => _pumpField(tester, latex: latex),
  );

  testWidgets('through the defaults of a host input', (tester) async {
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(
      initialLatex: r'a\frac{b}{c}d',
      clipboard: clipboard,
    );
    addTearDown(controller.dispose);
    final input = _HostInput(controller)..moveToStart();
    check(controller.selection.extent.offset).equals(0);
    input
      ..moveToEnd(extend: true)
      ..copy();
    await tester.pump();
    check(await clipboard.getPlainText()).equals(r'a\frac{b}{c}d');
    input.selectAll();
    check(controller.selectedLatex).equals(r'a\frac{b}{c}d');
    input.cut();
    await tester.pump();
    check(controller.latex).isEmpty;
    input.paste();
    await tester.pump();
    check(controller.latex).equals(r'a\frac{b}{c}d');
  });

  testWidgets('a paste that arrives after another edit is dropped', (
    tester,
  ) async {
    final (controller, input, clipboard) = await _pumpField(tester);
    await clipboard.setPlainText('y');
    input.paste();
    controller.insertSymbol('x');
    await tester.pump();
    await tester.pump();
    check(controller.latex).equals('x');
  });

  testWidgets('a read-only field copies, and never cuts or pastes', (
    tester,
  ) async {
    final (controller, input, clipboard) = await _pumpField(
      tester,
      latex: 'xy',
      readOnly: true,
    );
    input
      ..selectAll()
      ..copy();
    await tester.pump();
    check(await clipboard.getPlainText()).equals('xy');
    input
      ..cut()
      ..paste();
    await tester.pump();
    check(controller.latex).equals('xy');
  });

  testWidgets('LaTeX source is copied as it stands', (tester) async {
    final (controller, input, clipboard) = await _pumpField(
      tester,
      latex: r'\mathbb{R}',
    );
    await doubleTapRaw(
      tester,
      controller.document.root.children.single as RawLatexNode,
    );
    input
      ..selectAll()
      ..copy();
    await tester.pump();
    check(await clipboard.getPlainText()).equals(r'\mathbb{R}');
  });

  testWidgets('a keyboard hears of every copy and cut', (tester) async {
    final (controller, input, _) = await _pumpField(tester, latex: 'xy');
    final copied = <String>[];
    ControllerHostBinding.of(controller).onCopied = copied.add;
    input
      ..move(TraversalDirection.left, extend: true)
      ..copy();
    await tester.pump();
    input.cut();
    await tester.pump();
    check(copied).deepEquals(<String>['y', 'y']);
  });

  testWidgets('a field says whether it is private', (tester) async {
    await _pumpField(tester);
    final state = tester.state<MathFieldState>(find.byType(MathField));
    check(state.isPrivate).isFalse;
    await _pumpField(tester, isPrivate: true);
    check(tester.state<MathFieldState>(find.byType(MathField)).isPrivate)
        .isTrue;
  });
}
