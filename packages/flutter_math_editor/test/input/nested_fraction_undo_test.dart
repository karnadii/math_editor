import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;

void main() {
  test('consecutive collapsed typing still groups in one Undo', () {
    final controller = MathEditingController();
    addTearDown(controller.dispose);

    controller.typeCharacter('1');
    controller.typeCharacter('2');
    controller.typeCharacter('3');
    check(controller.latex).equals('123');

    controller.undo();
    check(controller.latex).isEmpty;
    check(controller.canUndo).isFalse;
  });

  testWidgets(
    'type nested fractions, replace the inner denominator, leave/re-enter it, and undo the exact edit',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final focus = FocusNode();
      final controller = MathEditingController();
      addTearDown(focus.dispose);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focus,
              clipboard: InMemoryMathClipboard(),
            ),
          ),
        ),
      );
      focus.requestFocus();
      await tester.pump();
      Future<void> key(LogicalKeyboardKey key, [String? char]) async {
        await tester.sendKeyEvent(key, character: char);
        await tester.pump();
      }

      await key(LogicalKeyboardKey.digit1, '1');
      await key(LogicalKeyboardKey.slash, '/');
      await key(LogicalKeyboardKey.digit2, '2');
      await key(LogicalKeyboardKey.slash, '/');
      await key(LogicalKeyboardKey.digit3, '3');
      check(controller.latex).equals(r'\frac{1}{\frac{2}{3}}');
      final outer = controller.document.root.children.single as FractionNode;
      final inner = outer.denominator.children.single as FractionNode;
      final outerPath = <SlotSegment>[SlotSegment(outer.id, 1)];
      final innerPath = <SlotSegment>[...outerPath, SlotSegment(inner.id, 1)];
      final before = MathPosition(slotPath: innerPath, offset: 1);
      check(controller.selection).equals(MathSelection.collapsed(before));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await key(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      final selected = MathSelection(
        base: before,
        extent: MathPosition(slotPath: innerPath, offset: 0),
      );
      check(controller.selection).equals(selected);
      check(controller.selectedLatex).equals('3');

      await key(LogicalKeyboardKey.digit4, '4');
      check(controller.latex).equals(r'\frac{1}{\frac{2}{4}}');
      check(controller.selection).equals(MathSelection.collapsed(before));

      await key(LogicalKeyboardKey.arrowRight);
      check(controller.selection.extent)
          .equals(MathPosition(slotPath: outerPath, offset: 1));
      await key(LogicalKeyboardKey.arrowLeft);
      check(controller.selection).equals(MathSelection.collapsed(before));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await key(LogicalKeyboardKey.keyZ);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      check(controller.latex).equals(r'\frac{1}{\frac{2}{3}}');
      check(controller.selection).equals(selected);
      check(tester.takeException()).isNull;
    },
  );
}
