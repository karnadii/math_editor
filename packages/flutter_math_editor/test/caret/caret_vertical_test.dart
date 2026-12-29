import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

Future<void> _pressShift(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  group('V. vertical navigation from after a structure', () {
    testWidgets('Up from after \\frac{abc}{d} lands at numerator END', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester, latex: r'\frac{abc}{d}');
      check(c.selection.extent).equals(MathPosition(offset: 1));
      final beforeX = caretAt(c, box).center.dx;
      await pressKeys(tester, 'U');
      final ext = c.selection.extent;
      check(ext.slotPath, because: '$ext').isNotEmpty;
      check(ext.offset, because: 'from x=$beforeX, $ext').equals(3);
    });

    testWidgets('Down from end of numerator goes to the nearest '
        'denominator caret', (tester) async {
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'\frac{abc}{defgh}',
      );
      await pressKeys(tester, '<<<<<');
      final before = c.selection.extent;
      final fromX = caretAt(c, box).center.dx;
      await pressKeys(tester, 'D');
      final toX = caretAt(c, box).center.dx;
      check(
        (toX - fromX).abs(),
        because: '$before -> ${c.selection.extent}',
      ).isLessThan(15);
    });

    testWidgets('Shift+Up keeps the raw base and enters the numerator', (
      tester,
    ) async {
      final (controller, _) = await pumpCaretField(
        tester,
        latex: r'\frac{abc}{d}',
      );
      final fraction = controller.document.root.children.single as FractionNode;
      final start = MathPosition(offset: 1);
      controller.selection = MathSelection.collapsed(start);
      await tester.pump();

      await _pressShift(tester, LogicalKeyboardKey.arrowUp);

      check(controller.selection.base).equals(start);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 3,
        ),
      );
    });

    testWidgets('Shift+Down keeps the raw base and enters the denominator', (
      tester,
    ) async {
      final (controller, _) = await pumpCaretField(
        tester,
        latex: r'\frac{abc}{defgh}',
      );
      final fraction = controller.document.root.children.single as FractionNode;
      final start = MathPosition(
        slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
        offset: 3,
      );
      controller.selection = MathSelection.collapsed(start);
      await tester.pump();

      await _pressShift(tester, LogicalKeyboardKey.arrowDown);

      check(controller.selection.base).equals(start);
      check(controller.selection.extent.slotPath)
          .deepEquals(<SlotSegment>[SlotSegment(fraction.id, 1)]);
    });
  });
}
