import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  group('MathSelection', () {
    test('collapsed factory produces a collapsed selection', () {
      final position = MathPosition(offset: 2);
      final selection = MathSelection.collapsed(position);
      check(selection.base).equals(position);
      check(selection.extent).equals(position);
      check(selection.isCollapsed).isTrue;
    });

    test('a range is not collapsed', () {
      final selection = MathSelection(
        base: MathPosition(offset: 1),
        extent: MathPosition(offset: 2),
      );
      check(selection.isCollapsed).isFalse;
    });

    test('normalizing a collapsed selection is a no-op', () {
      final selection = MathSelection.collapsed(
        MathPosition(slotPath: <SlotSegment>[fNum], offset: 1),
      );
      final normalized = selection.normalized(nestedDocument);
      check(identical(normalized, selection)).isTrue;
    });
  });

  group('MathSelection.normalized', () {
    test('numerator to denominator lifts to the root and covers the '
        'whole fraction', () {
      final selection = MathSelection(
        base: MathPosition(slotPath: <SlotSegment>[fNum], offset: 1),
        extent: MathPosition(slotPath: <SlotSegment>[fDen], offset: 0),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base).equals(MathPosition(offset: 1));
      check(normalized.extent).equals(MathPosition(offset: 2));
      check(normalized.base.slotPath).isEmpty;
      check(normalized.extent.slotPath).isEmpty;
    });

    test('root to inside a radical lifts the extent to the end of the '
        'fraction', () {
      final selection = MathSelection(
        base: MathPosition(offset: 1),
        extent: MathPosition(slotPath: <SlotSegment>[fDen, rRad], offset: 1),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base).equals(MathPosition(offset: 1));
      check(normalized.extent).equals(MathPosition(offset: 2));
    });

    test('two different subtrees lift to the root', () {
      final selection = MathSelection(
        base: MathPosition(slotPath: <SlotSegment>[fNum], offset: 0),
        extent: MathPosition(slotPath: <SlotSegment>[sSup], offset: 0),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base).equals(MathPosition(offset: 1));
      check(normalized.extent).equals(MathPosition(offset: 3));
    });

    test('same-slot selections are unchanged', () {
      final base = MathPosition(slotPath: <SlotSegment>[fNum], offset: 0);
      final extent = MathPosition(slotPath: <SlotSegment>[fNum], offset: 1);
      final selection = MathSelection(base: base, extent: extent);

      final normalized = selection.normalized(nestedDocument);
      check(normalized).equals(selection);
      check(identical(normalized, selection)).isTrue;
    });

    test('a deeper common ancestor is used when both ends share it', () {
      final selection = MathSelection(
        base: MathPosition(slotPath: <SlotSegment>[fDen], offset: 0),
        extent: MathPosition(slotPath: <SlotSegment>[fDen, rRad], offset: 0),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base.slotPath).deepEquals(<SlotSegment>[fDen]);
      check(normalized.base.offset).equals(0);
      check(normalized.extent.slotPath).deepEquals(<SlotSegment>[fDen]);
      check(normalized.extent.offset).equals(1);
    });

    test('a backward cross-slot drag keeps base after extent', () {
      final selection = MathSelection(
        base: MathPosition(slotPath: <SlotSegment>[fDen], offset: 0),
        extent: MathPosition(slotPath: <SlotSegment>[fNum], offset: 0),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base).equals(MathPosition(offset: 2));
      check(normalized.extent).equals(MathPosition(offset: 1));
    });

    test('a direct end in the LCA slot keeps its own offset', () {
      final selection = MathSelection(
        base: MathPosition(offset: 3),
        extent: MathPosition(slotPath: <SlotSegment>[sSup], offset: 0),
      );
      final normalized = selection.normalized(nestedDocument);

      check(normalized.base).equals(MathPosition(offset: 3));
      check(normalized.extent).equals(MathPosition(offset: 2));
    });
  });
}
