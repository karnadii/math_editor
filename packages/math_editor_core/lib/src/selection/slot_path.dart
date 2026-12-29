import '../model/ast.dart';
import '../model/math_document.dart';
import 'slot_segment.dart';

/// Resolves the slot addressed by [path] in [document].
///
/// Throws an [ArgumentError] when a segment names a node that is not a child
/// of the current slot, and a [RangeError] when a slot index is out of range.
MathSlot slotAtPath(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (final segment in path) {
    final childIndex = childIndexInSlot(slot, segment.nodeId);
    final slots = slot.children[childIndex].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
      throw RangeError.range(
        segment.slotIndex,
        0,
        slots.length - 1,
        'slotIndex',
        'No slot ${segment.slotIndex} on node ${segment.nodeId}',
      );
    }
    slot = slots[segment.slotIndex];
  }
  return slot;
}

/// Returns the index of the child with [nodeId] in [slot].
///
/// Throws an [ArgumentError] if no such child exists.
int childIndexInSlot(MathSlot slot, String nodeId) {
  final index = slot.children.indexWhere((child) => child.id == nodeId);
  if (index < 0) {
    throw ArgumentError.value(nodeId, 'nodeId', 'Node not found in slot');
  }
  return index;
}
