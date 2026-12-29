/// Virtual-keyboard parity: real key taps reach the same smart actions
/// as the hardware keyboard. Keys are found by their semantic labels.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:math_editor_core/math_editor_core.dart'
    show
        DelimiterNode,
        FractionNode,
        MathPosition,
        MathSelection,
        RadicalNode,
        ScriptNode,
        SlotSegment;

Widget _keyboard(MathEditingController controller) => MaterialApp(
  home: Scaffold(body: MathKeyboard(controller: controller)),
);

/// The finder key now sits on a `KeyedSubtree`; the label lives on the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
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

void main() {
  testWidgets('Backspace steps out of a slot, then deletes one atom', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(_keyboard(controller));
    final fraction = controller.document.root.children.single as FractionNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
        offset: 0,
      ),
    );
    await tester.pump();

    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(controller.selection.isCollapsed).isTrue;
    check(controller.latex).equals(r'\frac{a}{b}');
    check(controller.selection.extent).equals(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 1,
      ),
    );

    await tester.tap(_key('Backspace'));
    await tester.pump();
    check(controller.latex).equals(r'\frac{}{b}');
    check(controller.selection.extent).equals(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 0,
      ),
    );
  });

  testWidgets('Left parenthesis inserts a stretchy pair with caret inside', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    await tester.tap(_key('Left parenthesis'));
    await tester.pump();
    check(controller.latex).equals(r'\left(\right)');
    final delimiter = controller.document.root.children.single as DelimiterNode;
    check(delimiter.left).equals('(');
    check(delimiter.right).equals(')');
    check(delimiter.body.isEmpty).isTrue;
    check(controller.selection.extent).equals(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(delimiter.id, 0)],
        offset: 0,
      ),
    );
  });

  testWidgets('Fraction inserts empty placeholders and enters the numerator', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    await tester.tap(_key('Fraction'));
    await tester.pump();
    check(controller.latex).equals(r'\frac{}{}');
    final fraction = controller.document.root.children.single as FractionNode;
    check(fraction.numerator.isEmpty).isTrue;
    check(fraction.denominator.isEmpty).isTrue;
    check(controller.latex.contains('x')).isFalse;
    check(controller.selection.extent).equals(
      MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 0,
      ),
    );
  });

  for (final (label, expectedLatex, filledLatex, alternateOf)
      in <(String, String, String, String?)>[
        // A ScriptNode first in a slot encodes with an empty base so
        // the result stays decodable.
        ('Power, long-press for Subscript', r'{}^{}', r'{}^7', null),
        // Subscript is the power key's first alternate on 123.
        ('Subscript', r'{}_{}', r'{}_7', '123.power'),
        ('Square root, long-press for Nth root', r'\sqrt{}', r'\sqrt{7}', null),
      ]) {
    testWidgets('$label inserts an empty placeholder and enters it', (
      tester,
    ) async {
      final controller = MathEditingController();
      await tester.pumpWidget(_keyboard(controller));

      if (alternateOf case final id?) {
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(ValueKey<String>('math-key-$id'))),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await gesture.moveTo(
          tester.getCenter(
            find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0)),
          ),
        );
        await tester.pump();
        await gesture.up();
        await tester.pump();
      } else {
        await tester.tap(_key(label));
        await tester.pump();
      }
      check(controller.latex).equals(expectedLatex);
      check(controller.latex.contains('x')).isFalse;
      check(controller.latex.contains('2')).isFalse;
      final node = controller.document.root.children.single;
      check(node is ScriptNode || node is RadicalNode).isTrue;
      check(node.slots.length).equals(1);
      check(node.slots.single.isEmpty).isTrue;
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(node.id, 0)],
          offset: 0,
        ),
      );

      // The caret is in the empty slot, so typing fills it directly.
      await tester.tap(_key('7'));
      await tester.pump();
      check(controller.latex).equals(filledLatex);
    });
  }
}
