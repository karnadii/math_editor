import 'package:meta/meta.dart';

import '../model/math_document.dart';
import 'caret_order.dart' show compareCaretPositions, resolveCaret;
import 'math_position.dart';
import 'slot_path.dart';
import 'slot_segment.dart';

/// A collapsed caret or a range with raw endpoints; [base] stays put while
/// [extent] moves.
///
/// Input producers never lift endpoints to a common slot. Editing, rendering
/// and semantics call [normalized] explicitly when they need one effective
/// slot range.
@immutable
final class MathSelection {
  /// Creates a selection from a [base] and an [extent].
  ///
  /// [unwrapCandidate] records the origin of the selection. Only the
  /// range created by stage 1 of the Backspace select-then-unwrap flow may be
  /// unwrapped by the next Backspace; a range the user made by dragging,
  /// double-tapping, Shift+Arrow or select-all must be deleted instead.
  const MathSelection({
    required this.base,
    required this.extent,
    this.unwrapCandidate = false,
  });

  /// Creates a collapsed selection at [position].
  const MathSelection.collapsed(MathPosition position)
    : base = position,
      extent = position,
      unwrapCandidate = false;

  /// The raw anchor of the current caret or selection.
  final MathPosition base;

  /// The raw active end of the current caret or selection.
  final MathPosition extent;

  /// Whether this range was created by stage 1 of SmartInput's Backspace flow.
  ///
  /// See the constructor docs; user-made selections always leave this false.
  final bool unwrapCandidate;

  /// Whether both ends address the same caret.
  bool get isCollapsed => base == extent;

  /// Returns the effective same-slot range for consumers that require one
  /// slot, without changing this selection's raw endpoints.
  ///
  /// When a drag crosses slot boundaries, the common ancestor is the
  /// deepest slot shared by both paths. Each end that still lives below it
  /// is moved to the boundary of its child node at that level: the earlier
  /// end to the child's start, the later end to the child's end. The result
  /// therefore covers whole sibling nodes. Same-slot selections are
  /// returned unchanged.
  MathSelection normalized(MathDocument document) {
    if (isCollapsed) return this;
    // A stale end cannot be ordered or lifted; leave the selection
    // untouched instead of throwing from childIndexInSlot.
    if (resolveCaret(document, base) == null ||
        resolveCaret(document, extent) == null) {
      return this;
    }
    // A same-slot range never crosses a slot boundary, so there is
    // nothing to lift and no caret list to rebuild or search.
    if (_samePath(base.slotPath, extent.slotPath)) return this;

    final basePath = base.slotPath;
    final extentPath = extent.slotPath;
    final limit = basePath.length < extentPath.length
        ? basePath.length
        : extentPath.length;
    var prefixLength = 0;
    while (prefixLength < limit &&
        basePath[prefixLength] == extentPath[prefixLength]) {
      prefixLength++;
    }
    final ancestor = List<SlotSegment>.unmodifiable(
      basePath.sublist(0, prefixLength),
    );

    final baseIsEarlier = _baseIsEarlier(document);
    final newBase = _lift(document, base, ancestor, toStart: baseIsEarlier);
    final newExtent = _lift(
      document,
      extent,
      ancestor,
      toStart: !baseIsEarlier,
    );

    if (newBase == base && newExtent == extent) return this;
    return MathSelection(base: newBase, extent: newExtent);
  }

  bool _baseIsEarlier(MathDocument document) =>
      compareCaretPositions(document, base, extent) <= 0;

  static bool _samePath(List<SlotSegment> first, List<SlotSegment> second) {
    if (first.length != second.length) return false;
    for (var i = 0; i < first.length; i++) {
      if (first[i] != second[i]) return false;
    }
    return true;
  }

  static MathPosition _lift(
    MathDocument document,
    MathPosition position,
    List<SlotSegment> ancestor, {
    required bool toStart,
  }) {
    if (position.slotPath.length == ancestor.length) return position;
    final childSegment = position.slotPath[ancestor.length];
    final slot = slotAtPath(document, ancestor);
    final childIndex = childIndexInSlot(slot, childSegment.nodeId);
    return MathPosition(
      slotPath: ancestor,
      offset: toStart ? childIndex : childIndex + 1,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MathSelection &&
          other.base == base &&
          other.extent == extent &&
          other.unwrapCandidate == unwrapCandidate;

  @override
  int get hashCode => Object.hash(base, extent, unwrapCandidate);

  @override
  String toString() =>
      'MathSelection(base: $base, extent: $extent, '
      'unwrapCandidate: $unwrapCandidate)';
}
