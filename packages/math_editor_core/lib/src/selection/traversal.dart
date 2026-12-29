import '../model/ast.dart' show FractionNode;
import '../model/math_document.dart';
import 'caret_order.dart'
    show nextCaretPosition, previousCaretPosition, resolveCaret;
import 'math_position.dart';
import 'math_selection.dart';
import 'slot_path.dart';
import 'slot_segment.dart';

/// Returns the caret one step to the right of [position].
///
/// Walking right enters the first caret of each child slot and leaves it
/// after the child's last caret. At the end of the document, [position] is
/// returned unchanged.
///
/// With [intoTopSlot], Right out of a fraction's numerator skips
/// the denominator and lands past the whole fraction, so horizontal
/// movement through a fraction stays on its top line; the denominator is
/// still reached by Up/Down and by horizontal steps taken while the caret
/// is already inside it.
MathPosition moveRight(
  MathDocument document,
  MathPosition position, {
  bool intoTopSlot = false,
}) => _step(document, position, 1, intoTopSlot: intoTopSlot);

/// Returns the caret one step to the left of [position].
///
/// With the default linear walk this is the exact inverse of [moveRight].
/// Under [intoTopSlot] the two are near-inverses but not exact at the
/// denominator: Left from the denominator's start exits before the
/// fraction, and Right from there re-enters the numerator. At the start
/// of the document, [position] is returned unchanged. With
/// [intoTopSlot], Left into a fraction goes up into the numerator (its
/// right end) instead of into the denominator.
MathPosition moveLeft(
  MathDocument document,
  MathPosition position, {
  bool intoTopSlot = false,
}) => _step(document, position, -1, intoTopSlot: intoTopSlot);

/// Moves the extent of [selection] one step to the right.
///
/// With [extend] false the result is a collapsed caret one step past the
/// extent. With [extend] true the base is kept and the extent moves to the raw
/// caret produced by traversal, even when the endpoints cross a slot boundary.
MathSelection moveRightSelection(
  MathDocument document,
  MathSelection selection, {
  bool extend = false,
  bool intoTopSlot = false,
}) => _moveSelection(
  document,
  selection,
  1,
  extend: extend,
  intoTopSlot: intoTopSlot,
);

/// Moves the extent of [selection] one step to the left.
///
/// With [extend] false the result is a collapsed caret one step before the
/// extent. With [extend] true the base is kept and the extent moves to the raw
/// caret produced by traversal.
MathSelection moveLeftSelection(
  MathDocument document,
  MathSelection selection, {
  bool extend = false,
  bool intoTopSlot = false,
}) => _moveSelection(
  document,
  selection,
  -1,
  extend: extend,
  intoTopSlot: intoTopSlot,
);

/// Returns the first caret of the slot addressed by [position].
MathPosition positionAtStartOfSlot(MathPosition position) =>
    MathPosition(slotPath: position.slotPath, offset: 0);

/// Returns the caret just past the last child of [position]'s slot.
MathPosition positionAtEndOfSlot(MathDocument document, MathPosition position) {
  final slot = slotAtPath(document, position.slotPath);
  return MathPosition(slotPath: position.slotPath, offset: slot.length);
}

MathPosition _step(
  MathDocument document,
  MathPosition position,
  int delta, {
  required bool intoTopSlot,
}) {
  // A position left over from an older document is a no-op, not a
  // throw from slotAtPath/childIndexInSlot.
  if (resolveCaret(document, position) == null) return position;
  if (intoTopSlot) {
    final visual = delta > 0
        ? _nextVisualCaret(document, position)
        : _previousVisualCaret(document, position);
    return visual ?? position;
  }
  // Walk the slot tree directly; no full caret-list rebuild per step.
  final next = delta > 0
      ? nextCaretPosition(document, position)
      : previousCaretPosition(document, position);
  return next ?? position;
}

/// One Right step under the visual rule: like [nextCaretPosition],
/// except that leaving a fraction's numerator (slot 0) at its end skips
/// the denominator and lands past the fraction. A caret already inside
/// the denominator keeps walking there and exits past the fraction at
/// its end. Returns null at the end of the document.
MathPosition? _nextVisualCaret(MathDocument document, MathPosition position) {
  final path = position.slotPath;
  final slot = slotAtPath(document, path);
  final offset = position.offset;
  if (offset < slot.length) {
    final child = slot.children[offset];
    if (child.slots.isNotEmpty) {
      return MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(child.id, 0)],
        offset: 0,
      );
    }
    return MathPosition(slotPath: path, offset: offset + 1);
  }
  if (path.isEmpty) return null;
  final segment = path.last;
  final parentPath = path.sublist(0, path.length - 1);
  final parentSlot = slotAtPath(document, parentPath);
  final index = childIndexInSlot(parentSlot, segment.nodeId);
  final node = parentSlot.children[index];
  if (node is FractionNode && segment.slotIndex == 0) {
    // At the numerator's right end: skip the denominator entirely.
    return MathPosition(slotPath: parentPath, offset: index + 1);
  }
  return nextCaretPosition(document, position);
}

/// One Left step under the visual rule: entering a fraction from
/// the right goes up into its numerator (slot 0) at the numerator's right
/// end, and leaving any fraction slot at its start exits before the
/// fraction. A caret already inside the denominator keeps walking there
/// until its start. Returns null at the start of the document.
MathPosition? _previousVisualCaret(
  MathDocument document,
  MathPosition position,
) {
  final path = position.slotPath;
  final slot = slotAtPath(document, path);
  final offset = position.offset;
  if (offset > 0) {
    final child = slot.children[offset - 1];
    if (child is FractionNode) {
      return MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(child.id, 0)],
        offset: child.slots.first.length,
      );
    }
    final childSlots = child.slots;
    if (childSlots.isNotEmpty) {
      final slotIndex = childSlots.length - 1;
      return MathPosition(
        slotPath: <SlotSegment>[...path, SlotSegment(child.id, slotIndex)],
        offset: childSlots[slotIndex].length,
      );
    }
    return MathPosition(slotPath: path, offset: offset - 1);
  }
  if (path.isEmpty) return null;
  final segment = path.last;
  final parentPath = path.sublist(0, path.length - 1);
  final parentSlot = slotAtPath(document, parentPath);
  final index = childIndexInSlot(parentSlot, segment.nodeId);
  final node = parentSlot.children[index];
  if (node is FractionNode) {
    // At a fraction slot's left end: exit before the fraction instead of
    // stepping into the sibling slot below/above.
    return MathPosition(slotPath: parentPath, offset: index);
  }
  return previousCaretPosition(document, position);
}

MathSelection _moveSelection(
  MathDocument document,
  MathSelection selection,
  int delta, {
  required bool extend,
  required bool intoTopSlot,
}) {
  // Never normalize or step from a position left by an older document.
  if (resolveCaret(document, selection.base) == null ||
      resolveCaret(document, selection.extent) == null) {
    return selection;
  }
  if (!extend) {
    if (selection.isCollapsed) {
      return MathSelection.collapsed(
        _step(document, selection.extent, delta, intoTopSlot: intoTopSlot),
      );
    }
    // A plain Left/Right collapses to the near end of a non-empty
    // selection instead of stepping from the extent, like a text field.
    final normalized = selection.normalized(document);
    return MathSelection.collapsed(
      delta > 0 ? normalized.extent : normalized.base,
    );
  }
  final movedExtent = _step(
    document,
    selection.extent,
    delta,
    intoTopSlot: intoTopSlot,
  );
  return MathSelection(base: selection.base, extent: movedExtent);
}
