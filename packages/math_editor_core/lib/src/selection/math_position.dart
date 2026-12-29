import 'package:meta/meta.dart';

import 'slot_segment.dart';

/// A caret between children `offset - 1` and `offset` of a slot.
///
/// An empty [slotPath] addresses the document's root slot. The path is
/// copied into an unmodifiable list so a position cannot be mutated after
/// construction.
@immutable
final class MathPosition {
  /// Creates a caret at [offset] in the slot addressed by [slotPath].
  ///
  /// Throws a [RangeError] if [offset] is negative.
  factory MathPosition({
    List<SlotSegment> slotPath = const [],
    required int offset,
  }) {
    if (offset < 0) {
      throw RangeError.range(offset, 0, null, 'offset');
    }
    return MathPosition._(
      slotPath: List<SlotSegment>.unmodifiable(slotPath),
      offset: offset,
    );
  }

  const MathPosition._({required this.slotPath, required this.offset});

  /// The segments leading from the root slot to the caret's slot.
  final List<SlotSegment> slotPath;

  /// The caret's index in its slot, from zero to the slot's length.
  final int offset;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathPosition &&
          other.offset == offset &&
          _samePath(other.slotPath, slotPath);

  @override
  int get hashCode => Object.hash(offset, Object.hashAll(slotPath));

  @override
  String toString() => 'MathPosition(slotPath: $slotPath, offset: $offset)';

  static bool _samePath(List<SlotSegment> first, List<SlotSegment> second) {
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (first[i] != second[i]) return false;
    }
    return true;
  }
}
