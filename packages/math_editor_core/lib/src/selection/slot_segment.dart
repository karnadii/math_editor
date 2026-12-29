import 'package:meta/meta.dart';

/// One step from a slot's owner node into one of its slots.
///
/// A list of segments is a path from the root slot down to a nested slot.
@immutable
final class SlotSegment {
  /// Creates a segment addressing [slotIndex] of the node [nodeId].
  const SlotSegment(this.nodeId, this.slotIndex);

  /// The id of the node that owns the addressed slot.
  final String nodeId;

  /// The index of the addressed slot within the owner's `slots` list.
  final int slotIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SlotSegment &&
          other.nodeId == nodeId &&
          other.slotIndex == slotIndex;

  @override
  int get hashCode => Object.hash(nodeId, slotIndex);

  @override
  String toString() => 'SlotSegment($nodeId, $slotIndex)';
}
