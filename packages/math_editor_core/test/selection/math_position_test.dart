import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  group('SlotSegment', () {
    test('equality and hashCode are structural', () {
      final a = SlotSegment('n1', 0);
      final b = SlotSegment('n1', 0);
      final differentNode = SlotSegment('n2', 0);
      final differentSlot = SlotSegment('n1', 1);

      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(a == differentNode).isFalse;
      check(a == differentSlot).isFalse;
      check(a.nodeId).equals('n1');
      check(a.slotIndex).equals(0);
    });
  });

  group('MathPosition', () {
    test('an empty slot path means the root slot', () {
      final position = MathPosition(offset: 3);
      check(position.slotPath).isEmpty;
      check(position.offset).equals(3);
    });

    test('rejects a negative offset', () {
      check(() => MathPosition(offset: -1)).throws<RangeError>();
    });

    test('slotPath is defensively copied and unmodifiable', () {
      final path = <SlotSegment>[SlotSegment('n1', 0)];
      final position = MathPosition(slotPath: path, offset: 1);
      path.add(SlotSegment('n2', 1));

      check(position.slotPath).deepEquals(<SlotSegment>[SlotSegment('n1', 0)]);
      check(
        () => position.slotPath.add(SlotSegment('n3', 2)),
      ).throws<UnsupportedError>();
    });

    test('equality and hashCode are structural over path and offset', () {
      final a = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('f', 0)],
        offset: 1,
      );
      final b = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('f', 0)],
        offset: 1,
      );
      final otherOffset = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('f', 0)],
        offset: 0,
      );
      final otherPath = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('f', 1)],
        offset: 1,
      );

      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(a == otherOffset).isFalse;
      check(a == otherPath).isFalse;
      check(a == MathPosition(offset: 1)).isFalse;
    });

    test('a slot segment can be a distinct object and still compare equal', () {
      final a = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('r', 0), SlotSegment('s', 1)],
        offset: 2,
      );
      final b = MathPosition(
        slotPath: <SlotSegment>[SlotSegment('r', 0), SlotSegment('s', 1)],
        offset: 2,
      );
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
    });
  });
}
