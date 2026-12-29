import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, SlotSegment;

import 'caret_test_helpers.dart';

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  String? character,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final character in text.split('')) {
    final key = switch (character) {
      '\\' => LogicalKeyboardKey.backslash,
      'f' => LogicalKeyboardKey.keyF,
      'r' => LogicalKeyboardKey.keyR,
      'a' => LogicalKeyboardKey.keyA,
      'c' => LogicalKeyboardKey.keyC,
      _ => throw ArgumentError.value(character),
    };
    await tester.sendKeyEvent(key, character: character);
    await tester.pump();
  }
}

void main() {
  testWidgets('Tab with no empty placeholder exits the innermost structure', (
    tester,
  ) async {
    final (controller, _) = await pumpCaretField(
      tester,
      latex: r'\frac{\frac{a}{b}}{c}',
    );
    final outer = controller.document.root.children.single;
    final inner = (outer as FractionNode).numerator.children.single;

    await pressKeys(tester, '<<<<<<');
    check(controller.selection.extent.slotPath).deepEquals(<SlotSegment>[
      SlotSegment(outer.id, 0),
      SlotSegment(inner.id, 0),
    ]);

    await _press(tester, LogicalKeyboardKey.tab);

    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(outer.id, 0)]);
    check(controller.selection.extent.offset).equals(1);
  });

  testWidgets('Shift+Tab exits the innermost structure backwards', (
    tester,
  ) async {
    final (controller, _) = await pumpCaretField(
      tester,
      latex: r'\frac{\frac{a}{b}}{c}',
    );
    final outer = controller.document.root.children.single;
    final inner = (outer as FractionNode).numerator.children.single;

    await pressKeys(tester, '<<<<<<<');
    check(controller.selection.extent.offset).equals(0);
    check(controller.selection.extent.slotPath.length).equals(2);
    check(controller.selection.extent.slotPath.last.nodeId).equals(inner.id);

    await _press(tester, LogicalKeyboardKey.tab, shift: true);

    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(outer.id, 0)]);
    check(controller.selection.extent.offset).equals(0);
  });

  testWidgets('a second Home moves out one slot level', (tester) async {
    final (controller, _) = await pumpCaretField(
      tester,
      latex: r'\frac{\frac{a}{b}}{c}',
    );
    final outer = controller.document.root.children.single;
    final inner = (outer as FractionNode).numerator.children.single;

    await pressKeys(tester, '<<<<<<');
    await _press(tester, LogicalKeyboardKey.home);
    check(controller.selection.extent.offset).equals(0);
    check(controller.selection.extent.slotPath.length).equals(2);
    check(controller.selection.extent.slotPath.last.nodeId).equals(inner.id);

    await _press(tester, LogicalKeyboardKey.home);
    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(outer.id, 0)]);
    check(controller.selection.extent.offset).equals(0);

    await _press(tester, LogicalKeyboardKey.home);
    check(controller.selection.extent.slotPath).isEmpty;
    check(controller.selection.extent.offset).equals(0);
  });

  testWidgets('a second End moves out one slot level', (tester) async {
    final (controller, _) = await pumpCaretField(
      tester,
      latex: r'\frac{\frac{a}{b}}{c}',
    );
    final outer = controller.document.root.children.single;
    final inner = (outer as FractionNode).numerator.children.single;

    await pressKeys(tester, '<<<<<');
    check(controller.selection.extent.slotPath.length).equals(2);
    check(controller.selection.extent.slotPath.last.nodeId).equals(inner.id);
    check(controller.selection.extent.slotPath.last.slotIndex).equals(1);

    await _press(tester, LogicalKeyboardKey.end);
    check(controller.selection.extent.offset).equals(1);
    check(controller.selection.extent.slotPath.length).equals(2);

    await _press(tester, LogicalKeyboardKey.end);
    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(outer.id, 0)]);
    check(controller.selection.extent.offset).equals(1);

    await _press(tester, LogicalKeyboardKey.end);
    check(controller.selection.extent.slotPath).isEmpty;
    check(controller.selection.extent.offset).equals(1);
  });

  testWidgets('Tab preserves the next-placeholder jump', (tester) async {
    final (controller, _) = await pumpCaretField(tester, latex: r'\frac{a}{}');
    final fraction = controller.document.root.children.single;

    await _press(tester, LogicalKeyboardKey.home);
    await _press(tester, LogicalKeyboardKey.tab);

    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(fraction.id, 1)]);
    check(controller.selection.extent.offset).equals(0);
  });

  testWidgets('Shift+Tab preserves backward placeholder navigation', (
    tester,
  ) async {
    final (controller, _) = await pumpCaretField(tester, latex: r'\frac{}{x}');
    final fraction = controller.document.root.children.single as FractionNode;
    final emptyIndex = fraction.slots.indexWhere((slot) => slot.isEmpty);

    await _press(tester, LogicalKeyboardKey.tab, shift: true);

    check(controller.selection.extent.slotPath)
        .deepEquals(<SlotSegment>[SlotSegment(fraction.id, emptyIndex)]);
    check(controller.selection.extent.offset).equals(0);
  });

  testWidgets('Tab still commits command mode instead of navigating', (
    tester,
  ) async {
    final (controller, _) = await pumpCaretField(tester);

    await _type(tester, r'\frac');
    await _press(tester, LogicalKeyboardKey.tab);

    check(controller.document.root.children.single).isA<FractionNode>();
    check(controller.latex).equals(r'\frac{}{}');
  });

  testWidgets('Shift+Tab still commits command mode instead of navigating', (
    tester,
  ) async {
    final (controller, _) = await pumpCaretField(tester);

    await _type(tester, r'\frac');
    await _press(tester, LogicalKeyboardKey.tab, shift: true);

    check(controller.document.root.children.single).isA<FractionNode>();
    check(controller.latex).equals(r'\frac{}{}');
  });

  testWidgets('Tab and Shift+Tab retain focus fallback at the root', (
    tester,
  ) async {
    final first = FocusNode();
    final second = FocusNode();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              MathField(
                controller: MathEditingController(initialLatex: 'a'),
                focusNode: first,
              ),
              MathField(
                controller: MathEditingController(initialLatex: 'b'),
                focusNode: second,
              ),
            ],
          ),
        ),
      ),
    );
    first.requestFocus();
    await tester.pump();

    await _press(tester, LogicalKeyboardKey.tab);
    check(second.hasFocus).isTrue;

    await _press(tester, LogicalKeyboardKey.tab, shift: true);
    check(first.hasFocus).isTrue;
  });
}
