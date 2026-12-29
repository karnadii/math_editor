import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:test/test.dart';

import 'test_fixtures.dart';

void main() {
  group('moveRight / moveLeft', () {
    test('walk down the nested fixture in the exact linear order', () {
      var position = nestedCaretOrder.first;
      final visited = <MathPosition>[position];
      for (var i = 1; i < nestedCaretOrder.length; i++) {
        position = moveRight(nestedDocument, position);
        visited.add(position);
      }

      check(visited).deepEquals(nestedCaretOrder);
    });

    test('walk back up the nested fixture in the exact reverse order', () {
      var position = nestedCaretOrder.last;
      final visited = <MathPosition>[position];
      for (var i = 1; i < nestedCaretOrder.length; i++) {
        position = moveLeft(nestedDocument, position);
        visited.add(position);
      }

      check(visited).deepEquals(nestedCaretOrder.reversed.toList());
    });

    test('a full walk visits every caret exactly once in each direction', () {
      final forward = <MathPosition>[];
      var position = nestedCaretOrder.first;
      while (true) {
        forward.add(position);
        final next = moveRight(nestedDocument, position);
        if (next == position) break;
        position = next;
      }

      check(forward.length).equals(nestedCaretOrder.length);
      check(forward.toSet().length).equals(forward.length);
      check(forward).unorderedEquals(nestedCaretOrder);

      final backward = <MathPosition>[];
      position = nestedCaretOrder.last;
      while (true) {
        backward.add(position);
        final previous = moveLeft(nestedDocument, position);
        if (previous == position) break;
        position = previous;
      }

      check(backward).deepEquals(forward.reversed.toList());
      check(backward.toSet().length).equals(backward.length);
    });

    test('entering and exiting a slot is observable', () {
      final beforeFraction = MathPosition(offset: 1);
      final afterFraction = MathPosition(offset: 2);

      check(
        moveRight(nestedDocument, beforeFraction),
      ).equals(MathPosition(slotPath: <SlotSegment>[fNum], offset: 0));
      check(
        moveLeft(nestedDocument, afterFraction),
      ).equals(MathPosition(slotPath: <SlotSegment>[fDen], offset: 1));
    });

    test('moves clamp at the start and the end of the document', () {
      check(
        moveLeft(nestedDocument, nestedCaretOrder.first),
      ).equals(nestedCaretOrder.first);
      check(
        moveRight(nestedDocument, nestedCaretOrder.last),
      ).equals(nestedCaretOrder.last);
    });

    test('an empty document has exactly one caret position', () {
      final document = MathDocument(root: MathSlot.empty);
      final only = MathPosition(offset: 0);
      check(moveLeft(document, only)).equals(only);
      check(moveRight(document, only)).equals(only);
    });
  });

  group('moveLeftSelection / moveRightSelection', () {
    test('without extend the selection collapses at the new caret', () {
      final collapsed = MathSelection.collapsed(MathPosition(offset: 0));
      final right = moveRightSelection(nestedDocument, collapsed);
      check(right.isCollapsed).isTrue;
      check(right.base).equals(MathPosition(offset: 1));
    });

    test('extend keeps base and moves extent right', () {
      var selection = MathSelection.collapsed(MathPosition(offset: 0));

      selection = moveRightSelection(nestedDocument, selection, extend: true);
      check(selection.base).equals(MathPosition(offset: 0));
      check(selection.extent).equals(MathPosition(offset: 1));
      check(selection.isCollapsed).isFalse;

      selection = moveRightSelection(nestedDocument, selection, extend: true);
      check(selection.base).equals(MathPosition(offset: 0));
      check(
        selection.extent,
      ).equals(MathPosition(slotPath: <SlotSegment>[fNum], offset: 0));
    });

    test('extend keeps base and moves extent left', () {
      var selection = MathSelection.collapsed(MathPosition(offset: 2));
      selection = moveLeftSelection(nestedDocument, selection, extend: true);
      check(selection.base).equals(MathPosition(offset: 2));
      check(
        selection.extent,
      ).equals(MathPosition(slotPath: <SlotSegment>[fDen], offset: 1));
    });

    test('extending across a slot boundary keeps raw endpoints', () {
      final collapsed = MathSelection.collapsed(MathPosition(offset: 1));
      final extended = moveRightSelection(
        nestedDocument,
        collapsed,
        extend: true,
      );

      check(extended.base).equals(MathPosition(offset: 1));
      check(
        extended.extent,
      ).equals(MathPosition(slotPath: <SlotSegment>[fNum], offset: 0));
      check(extended.base.slotPath).isEmpty;
      check(extended.extent.slotPath).isNotEmpty;
      check(
        extended.normalized(nestedDocument).extent,
      ).equals(MathPosition(offset: 2));
    });

    test('extending left across a slot boundary keeps raw endpoints', () {
      final collapsed = MathSelection.collapsed(MathPosition(offset: 2));
      final extended = moveLeftSelection(
        nestedDocument,
        collapsed,
        extend: true,
      );

      check(extended.base).equals(MathPosition(offset: 2));
      check(
        extended.extent,
      ).equals(MathPosition(slotPath: <SlotSegment>[fDen], offset: 1));
      check(
        extended.normalized(nestedDocument).base,
      ).equals(MathPosition(offset: 2));
      check(
        extended.normalized(nestedDocument).extent,
      ).equals(MathPosition(offset: 1));
    });
  });

  group('Home / End helpers', () {
    test('positionAtStartOfSlot resets the offset to zero', () {
      final position = MathPosition(slotPath: <SlotSegment>[fNum], offset: 1);
      final start = positionAtStartOfSlot(position);
      check(start.slotPath).deepEquals(position.slotPath);
      check(start.offset).equals(0);
    });

    test('positionAtEndOfSlot uses the slot length', () {
      final position = MathPosition(slotPath: <SlotSegment>[fDen], offset: 0);
      final end = positionAtEndOfSlot(nestedDocument, position);
      check(end.slotPath).deepEquals(position.slotPath);
      check(end.offset).equals(1);
    });

    test('End of the root slot is the last caret', () {
      final end = positionAtEndOfSlot(nestedDocument, MathPosition(offset: 0));
      check(end).equals(nestedCaretOrder.last);
    });

    test('an empty slot has the same start and end', () {
      final position = MathPosition(slotPath: <SlotSegment>[sSup], offset: 0);
      final start = positionAtStartOfSlot(position);
      final end = positionAtEndOfSlot(nestedDocument, position);
      check(start).equals(end);
    });
  });
}
