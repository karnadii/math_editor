/// Controller and focus-node swaps keep the field-owned
/// host binding (focus, tap-region group, read-only gate) in sync, and a
/// switch to read-only cancels an open command buffer.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';

import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show MatrixEditing;
import 'package:math_editor_core/math_editor_core.dart'
    show MatrixNode, MathPosition, MathSelection, SlotSegment;

import '../support/keyboard_pages.dart';

Widget _app(Widget body) => MaterialApp(home: Scaffold(body: body));

/// The finder key sits on a `KeyedSubtree`; the label lives on the engine's
/// single semantics node beneath it.
Finder _vkey(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// Types `\f` so a command buffer is open at the caret.
Future<void> _openCommandBuffer(WidgetTester tester) async {
  await _press(tester, LogicalKeyboardKey.backslash);
  await _press(tester, LogicalKeyboardKey.keyF);
}

/// Pumps a field whose host rebuilds on every `onChanged`, and returns the
/// callback that flips it to read-only.
Future<VoidCallback> _pumpRebuildingHost(
  WidgetTester tester,
  MathEditingController controller,
  FocusNode focus,
) async {
  var readOnly = false;
  var edits = 0;
  late StateSetter rebuild;
  await tester.pumpWidget(
    _app(
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return Column(
            children: [
              Text('$edits'),
              MathField(
                controller: controller,
                focusNode: focus,
                readOnly: readOnly,
                keyboardType: MathKeyboardType.none,
                onChanged: (_) => setState(() => edits++),
              ),
            ],
          );
        },
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return () => rebuild(() => readOnly = true);
}

void main() {
  group('a host that rebuilds from onChanged', () {
    testWidgets('survives the switch with an open command buffer', (
      tester,
    ) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      final makeReadOnly = await _pumpRebuildingHost(tester, controller, focus);
      await _openCommandBuffer(tester);

      makeReadOnly();
      await tester.pump();

      check(tester.takeException()).isNull;
      check(controller.latex).equals('');
      check(controller.effectiveReadOnly).isTrue;
    });

    testWidgets('survives the switch with an open raw-source edit', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\mathbb{R}');
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      final makeReadOnly = await _pumpRebuildingHost(tester, controller, focus);
      final initial = controller.latex;
      final point = tester.getCenter(find.byType(RenderMathEditable));
      await tester.tapAt(point);
      await tester.pump();
      await tester.tapAt(point);
      await tester.pump();
      await tester.pump();
      check(controller.latex == initial).isFalse;

      makeReadOnly();
      await tester.pump();

      check(tester.takeException()).isNull;
      check(controller.latex).equals(initial);
      check(controller.effectiveReadOnly).isTrue;
    });
  });

  group('controller swap keeps the host binding in sync', () {
    testWidgets('hardware keys stay gated by the focused read-only field', (
      tester,
    ) async {
      final first = MathEditingController(initialLatex: 'x');
      final second = MathEditingController(initialLatex: 'y+2');
      final focus = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(focus.dispose);

      Widget build(MathEditingController controller) => _app(
        SizedBox(
          width: 300,
          child: MathField(
            controller: controller,
            focusNode: focus,
            readOnly: true,
            keyboardType: MathKeyboardType.none,
          ),
        ),
      );

      await tester.pumpWidget(build(first));
      focus.requestFocus();
      await tester.pump();

      await tester.pumpWidget(build(second));
      await tester.pump();

      check(
        second.effectiveReadOnly,
        because: 'the focused read-only field gates the new controller',
      ).isTrue;
      check(
        ControllerHostBinding.of(first).focusedTapRegionGroup.value,
        because: 'the old controller no longer owns the field',
      ).isNull;
      check(ControllerHostBinding.of(second).focusedTapRegionGroup.value)
          .isNotNull();

      await _press(tester, LogicalKeyboardKey.backspace);
      await _press(tester, LogicalKeyboardKey.keyZ);
      check(second.latex).equals('y+2');
    });

    testWidgets('IME input stays gated after the swap', (tester) async {
      final first = MathEditingController(initialLatex: 'x');
      final second = MathEditingController(initialLatex: 'y+2');
      final focus = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(focus.dispose);

      Widget build(MathEditingController controller) => _app(
        SizedBox(
          width: 300,
          child: MathField(
            controller: controller,
            focusNode: focus,
            readOnly: true,
            keyboardType: MathKeyboardType.system,
          ),
        ),
      );

      await tester.pumpWidget(build(first));
      focus.requestFocus();
      await tester.pump();

      await tester.pumpWidget(build(second));
      await tester.pump();

      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'y+2z',
          selection: TextSelection.collapsed(offset: 4),
        ),
      );
      await tester.pump();

      check(second.latex).equals('y+2');
    });

    testWidgets(
      'hosted keyboard follows the swap for Tab, arrows and matrix cells',
      (tester) async {
        final first = MathEditingController(initialLatex: 'a')
          ..insertSymbol('b');
        final second = MathEditingController(
          initialLatex: r'\begin{pmatrix}a&\\c&d\end{pmatrix}',
        )..insertSymbol('z');
        final focus = FocusNode();
        addTearDown(first.dispose);
        addTearDown(second.dispose);
        addTearDown(focus.dispose);

        Widget build(MathEditingController controller) => MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: SizedBox(
                width: 600,
                child: MathField(
                  controller: controller,
                  focusNode: focus,
                  keyboardType: MathKeyboardType.custom,
                ),
              ),
            ),
          ),
        );

        await tester.pumpWidget(build(first));
        focus.requestFocus();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        final matrix = second.document.root.children
            .whereType<MatrixNode>()
            .single;
        second.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 0,
          ),
        );

        await tester.pumpWidget(build(second));
        await tester.pump();

        check(
          ControllerHostBinding.of(second).focusedTapRegionGroup.value,
          because: 'the hosted keyboard joins the field group',
        ).isNotNull();

        final beforeArrow = second.selection;
        await tester.tap(_vkey('Right arrow'));
        await tester.pump();
        check(second.selection == beforeArrow).isFalse;

        await showPage(tester, 'fx', settles: false);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump();

        await tester.tap(_vkey('Tab, long-press for Previous cell, Next cell'));
        await tester.pump();
        check(MatrixEditing.locate(second.value)?.cellIndex).equals(1);

        final cellBefore = MatrixEditing.locate(second.value)!.cellIndex;
        final gesture = await tester.startGesture(
          tester.getCenter(
            find.byKey(const ValueKey<String>('math-key-fx.tab')),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await gesture.moveTo(
          tester.getCenter(
            find.byKey(LayeredKeyboardWidgetKeys.alternateCell(1)),
          ),
        );
        await tester.pump();
        await gesture.up();
        await tester.pump();
        check(MatrixEditing.locate(second.value)?.cellIndex)
            .equals(cellBefore + 1);

        final secondBeforeUndo = second.latex;
        final firstBeforeUndo = first.latex;
        await tester.tap(
          find.byKey(const ValueKey<String>('math-keyboard-undo')),
        );
        await tester.pump();
        check(
          second.latex == secondBeforeUndo,
          because: 'undo targets the swapped-in controller',
        ).isFalse;
        check(first.latex).equals(firstBeforeUndo);
      },
    );

    testWidgets('standalone keyboard tap stays inside the field', (
      tester,
    ) async {
      final first = MathEditingController(initialLatex: 'x');
      final second = MathEditingController(initialLatex: 'y+2');
      final focus = FocusNode();
      addTearDown(first.dispose);
      addTearDown(second.dispose);
      addTearDown(focus.dispose);

      Widget build(MathEditingController controller) => _app(
        Column(
          children: <Widget>[
            SizedBox(
              height: 100,
              child: MathField(
                controller: controller,
                focusNode: focus,
                readOnly: true,
                keyboardType: MathKeyboardType.none,
              ),
            ),
            MathKeyboard(controller: controller),
          ],
        ),
      );

      await tester.pumpWidget(build(first));
      focus.requestFocus();
      await tester.pump();

      await tester.pumpWidget(build(second));
      await tester.pump();

      await tester.tap(_vkey('7'));
      await tester.pump();

      check(
        focus.hasFocus,
        because: 'the key tap belongs to the field tap region',
      ).isTrue;
      check(second.latex).equals('y+2');
    });
  });

  group('focus node swap', () {
    testWidgets('clears the stale focused owner', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final first = FocusNode();
      final second = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      Widget build(FocusNode node) => _app(
        MathField(
          controller: controller,
          focusNode: node,
          readOnly: true,
          keyboardType: MathKeyboardType.none,
        ),
      );

      await tester.pumpWidget(build(first));
      first.requestFocus();
      await tester.pump();
      check(controller.effectiveReadOnly).isTrue;

      await tester.pumpWidget(build(second));
      await tester.pump();

      check(second.hasFocus).isFalse;
      check(
        controller.effectiveReadOnly,
        because: 'no focused field owns the controller after the swap',
      ).isFalse;
    });
  });

  group('command buffer on a switch to readOnly', () {
    testWidgets('owned controller cancels the buffer', (tester) async {
      final focus = FocusNode();
      final changes = <String>[];
      addTearDown(focus.dispose);

      Widget build({required bool readOnly}) => _app(
        MathField(
          focusNode: focus,
          readOnly: readOnly,
          keyboardType: MathKeyboardType.none,
          onChanged: changes.add,
        ),
      );

      await tester.pumpWidget(build(readOnly: false));
      focus.requestFocus();
      await tester.pump();
      await _openCommandBuffer(tester);
      final controller = tester
          .state<MathFieldState>(find.byType(MathField))
          .effectiveController;
      check(controller.latex.isEmpty).isFalse;

      changes.clear();
      await tester.pumpWidget(build(readOnly: true));
      await tester.pump();

      check(controller.latex).equals('');
      check(find.byType(CommandPopover).evaluate()).isEmpty;

      focus.unfocus();
      await tester.pump();
      check(controller.latex).equals('');
      check(changes.every((value) => value == '')).isTrue;
    });

    testWidgets('external controller cancels before the read-only gate', (
      tester,
    ) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      final changes = <String>[];
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);

      Widget build({required bool readOnly}) => _app(
        MathField(
          controller: controller,
          focusNode: focus,
          readOnly: readOnly,
          keyboardType: MathKeyboardType.none,
          onChanged: changes.add,
        ),
      );

      await tester.pumpWidget(build(readOnly: false));
      focus.requestFocus();
      await tester.pump();
      await _openCommandBuffer(tester);
      check(controller.latex.isEmpty).isFalse;

      changes.clear();
      await tester.pumpWidget(build(readOnly: true));
      await tester.pump();
      final undoAfterSwitch = controller.undoDepth;
      final changesAfterSwitch = changes.length;

      check(controller.latex).equals('');

      focus.unfocus();
      await tester.pump();
      check(controller.undoDepth).equals(undoAfterSwitch);
      check(changes.length).equals(changesAfterSwitch);
      check(changes.every((value) => value == '')).isTrue;
      check(controller.latex).equals('');
    });
  });
}
