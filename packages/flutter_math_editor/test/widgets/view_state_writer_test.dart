/// `MathFieldState` is the single writer of the render box's caret,
/// selection and error marks, and caret moves stay paint-only.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

MathFieldState _state(WidgetTester tester) =>
    tester.state<MathFieldState>(find.byType(MathField));

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

Future<FocusNode> _pumpFocused(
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
          keyboardType: MathKeyboardType.none,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return focus;
}

void main() {
  testWidgets('a caret move writes view state once and never re-lays out', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x+y');
    addTearDown(controller.dispose);
    await _pumpFocused(tester, controller);
    final box = _box(tester);
    final layouts = box.debugLayoutCount;
    final writes = box.debugViewStateWrites;
    final document = controller.document;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();

    check(box.debugViewStateWrites - writes).equals(1);
    check(box.debugLayoutCount).equals(layouts);
    check(identical(controller.document, document)).isTrue;
  });

  testWidgets('an error-mark change writes view state once', (tester) async {
    final controller = MathEditingController(initialLatex: 'x+1');
    addTearDown(controller.dispose);
    await _pumpFocused(tester, controller);
    final box = _box(tester);
    final writes = box.debugViewStateWrites;
    final layouts = box.debugLayoutCount;
    final first = controller.document.root.children.first;

    controller.setErrorNodeIds(<String>[first.id]);
    await tester.pump();

    check(box.debugViewStateWrites - writes).equals(1);
    check(box.debugLayoutCount).equals(layouts);
    check(box.errorNodeIds).deepEquals(<String>{first.id});

    controller.clearErrorNodeIds();
    await tester.pump();
    check(box.errorNodeIds).isEmpty;
  });

  testWidgets('selection drags stay paint-only', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    addTearDown(controller.dispose);
    final focus = await _pumpFocused(tester, controller);
    final box = _box(tester);
    final layouts = box.debugLayoutCount;
    final document = controller.document;
    final atoms = box.hitMap.hitBoxes
        .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
        .toList();
    final start = box.localToGlobal(
      Offset(atoms.first.rect.left + 1, atoms.first.rect.center.dy),
    );
    final end = box.localToGlobal(
      Offset(atoms.last.rect.right - 1, atoms.last.rect.center.dy),
    );

    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await gesture.moveTo(start + (end - start) * 0.5);
    await tester.pump();
    await gesture.moveTo(end);
    await gesture.up();
    await tester.pump();

    check(focus.hasFocus).isTrue;
    check(controller.selection.isCollapsed).isFalse;
    check(box.debugLayoutCount).equals(layouts);
    check(identical(controller.document, document)).isTrue;
  });

  testWidgets('the field state asked for no second view sync', (tester) async {
    final controller = MathEditingController(initialLatex: 'x');
    addTearDown(controller.dispose);
    await _pumpFocused(tester, controller);
    final state = _state(tester);
    final box = _box(tester);
    final writes = box.debugViewStateWrites;
    final setStates = state.debugSetStateCalls;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();

    // One semantics rebuild and one view-state write: a duplicated writer
    // would show up as extra writes without extra setState calls.
    check(state.debugSetStateCalls - setStates).equals(1);
    check(box.debugViewStateWrites - writes).equals(1);
  });
}
