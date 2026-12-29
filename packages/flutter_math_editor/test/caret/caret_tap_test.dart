/// Tap-to-place caret tests.
///
/// The probe's `1/2` cases only asserted an empty slot path — they "passed"
/// because the tap was a no-op on the root fallback. These tests assert the
/// caret actually lands at the end of the content.
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

void main() {
  group('T. tap-to-place past a trailing structure', () {
    for (final dx in <double>[-1, 10, 40]) {
      testWidgets('tap right of `x^2` (dx=$dx) lands after the script', (
        tester,
      ) async {
        final (c, box) = await pumpCaretField(tester, latex: 'x^2');
        c.selection = MathSelection.collapsed(MathPosition(offset: 0));
        await tester.pump();
        final point = box.localToGlobal(
          Offset(box.size.width + dx, box.size.height / 2),
        );
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 400));
        check(c.selection.extent.slotPath, because: '${c.selection}').isEmpty;
        check(c.selection.extent.offset, because: '${c.selection}').equals(2);
      });
    }

    for (final dx in <double>[-1, 10, 40]) {
      testWidgets('tap right of `1/2` (dx=$dx) lands after the fraction', (
        tester,
      ) async {
        final (c, box) = await pumpCaretField(tester, latex: r'\frac{1}{2}');
        c.selection = MathSelection.collapsed(MathPosition(offset: 0));
        await tester.pump();
        final point = box.localToGlobal(
          Offset(box.size.width + dx, box.size.height / 2),
        );
        await tester.tapAt(point);
        await tester.pump(const Duration(milliseconds: 400));
        check(c.selection.extent.slotPath, because: '${c.selection}').isEmpty;
        // The root has a single child (the fraction), so the end is offset 1.
        check(c.selection.extent.offset, because: '${c.selection}').equals(1);
      });
    }

    testWidgets('tap in the right padding of a fraction lands at an end', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(
        tester,
        latex: r'\frac{1}{xxxxxx}+y',
      );
      final numeral = box.hitMap.hitBoxes.first;
      final xs = box.hitMap.hitBoxes.map((h) => h.rect.right).toList()..sort();
      final denomRight = xs[xs.length - 3];
      final point = box.localToGlobal(
        Offset(denomRight - 2, numeral.rect.center.dy),
      );
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 400));
      final ext = c.selection.extent;
      // The tapped row is the lower one; landing at its end is the padded
      // equivalent of tapping past the content. Assert it is a slot end.
      final samePath = MathPosition(slotPath: ext.slotPath, offset: 0);
      final sameSlot = enumerateCarets(c.document)
          .where(
            (p) => MathPosition(slotPath: p.slotPath, offset: 0) == samePath,
          )
          .map((p) => p.offset);
      check(ext.offset, because: '$ext').equals(sameSlot.reduce(max));
    });

    testWidgets('tapping a structure boundary caret centre lands on it', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester, latex: r'a+\frac{1}{2}x^2');
      // Offset 2 is just after the fraction; its rect used to be the x=0
      // fallback, so no tap could land there.
      final target = MathPosition(offset: 2);
      final rect = box.hitMap.caretRect(target);
      final point = box.localToGlobal(rect.center);
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 400));
      check(c.selection.extent, because: '${c.selection}').equals(target);
    });

    testWidgets('tapping the blank area left of the content clamps to start', (
      tester,
    ) async {
      final (c, box) = await pumpCaretField(tester, latex: r'x^2');
      c.selection = MathSelection.collapsed(MathPosition(offset: 2));
      await tester.pump();
      final point = box.localToGlobal(Offset(-3, box.size.height / 2));
      await tester.tapAt(point);
      await tester.pump(const Duration(milliseconds: 400));
      check(
        c.selection.extent,
        because: '${c.selection}',
      ).equals(MathPosition(offset: 0));
    });
  });
}
