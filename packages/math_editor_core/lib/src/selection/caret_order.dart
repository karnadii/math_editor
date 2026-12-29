import '../model/ast.dart';
import '../model/math_document.dart';
import 'math_position.dart';
import 'slot_path.dart';
import 'slot_segment.dart';

/// Returns every caret position of [document] in linear traversal order.
///
/// A slot contributes its own boundaries in order; on reaching child `k`
/// the walk enters each of that child's slots before continuing to the
/// boundary after `k`. Leaf children contribute no positions of their own.
List<MathPosition> allCaretPositions(MathDocument document) {
  final result = <MathPosition>[];
  _collectSlot(document.root, const <SlotSegment>[], result);
  return result;
}

/// The caret one step after [position], or null at the end of the document.
///
/// Walks the slot tree directly instead of rebuilding the whole caret list and
/// searching it with `indexOf`.
MathPosition? nextCaretPosition(MathDocument document, MathPosition position) {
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
  return _stepOutOfSlot(document, path, forward: true);
}

/// The caret one step before [position], or null at the start of the document.
MathPosition? previousCaretPosition(
  MathDocument document,
  MathPosition position,
) {
  final path = position.slotPath;
  final slot = slotAtPath(document, path);
  final offset = position.offset;
  if (offset > 0) {
    final child = slot.children[offset - 1];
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
  return _stepOutOfSlot(document, path, forward: false);
}

MathPosition? _stepOutOfSlot(
  MathDocument document,
  List<SlotSegment> path, {
  required bool forward,
}) {
  final segment = path.last;
  final parentPath = path.sublist(0, path.length - 1);
  final parentSlot = slotAtPath(document, parentPath);
  final index = childIndexInSlot(parentSlot, segment.nodeId);
  final node = parentSlot.children[index];
  final siblingSlot = forward ? segment.slotIndex + 1 : segment.slotIndex - 1;
  if (siblingSlot >= 0 && siblingSlot < node.slots.length) {
    final target = node.slots[siblingSlot];
    return MathPosition(
      slotPath: <SlotSegment>[...parentPath, SlotSegment(node.id, siblingSlot)],
      offset: forward ? 0 : target.length,
    );
  }
  return MathPosition(
    slotPath: parentPath,
    offset: forward ? index + 1 : index,
  );
}

/// A [MathPosition] whose path segments are replaced by the indices of their
/// nodes in the parent slot.
///
/// Comparing two resolved carets is O(path length) and never re-scans a
/// slot's children, so it is safe to do for every slot in a traversal. Returned by [resolveCaret].
final class ResolvedCaret {
  /// Creates a resolved caret from parallel child/slot index lists and an
  /// offset inside the addressed slot.
  const ResolvedCaret(this.childIndices, this.slotIndices, this.offset);

  /// Index of each addressed node in its parent slot.
  final List<int> childIndices;

  /// The slot index on each addressed node.
  final List<int> slotIndices;

  /// The caret's offset inside its slot.
  final int offset;

  /// Document-order comparison: negative if this caret precedes [other],
  /// positive if it follows, zero if they are the same caret.
  int compare(ResolvedCaret other) {
    final a = childIndices;
    final b = other.childIndices;
    final limit = a.length < b.length ? a.length : b.length;
    var prefix = 0;
    while (prefix < limit &&
        a[prefix] == b[prefix] &&
        slotIndices[prefix] == other.slotIndices[prefix]) {
      prefix++;
    }
    if (prefix < limit) {
      if (a[prefix] != b[prefix]) return a[prefix] < b[prefix] ? -1 : 1;
      return slotIndices[prefix] < other.slotIndices[prefix] ? -1 : 1;
    }
    if (a.length == b.length) {
      return offset == other.offset ? 0 : (offset < other.offset ? -1 : 1);
    }
    if (a.length < b.length) {
      // `other` lives inside child `b[prefix]` of this caret's slot: it is
      // after this caret at offset k when k <= that child's index.
      return offset <= b[prefix] ? -1 : 1;
    }
    // This caret lives inside child `a[prefix]` of the other caret's slot.
    return other.offset <= a[prefix] ? 1 : -1;
  }
}

/// Resolves [position] against [document], or returns null when it is stale.
///
/// A position is stale when its path names a node or slot that no longer
/// exists, or when its offset lies outside the addressed slot. Callers use a
/// null result to turn stale navigation into a no-op.
ResolvedCaret? resolveCaret(MathDocument document, MathPosition position) {
  var slot = document.root;
  final childIndices = <int>[];
  final slotIndices = <int>[];
  for (final segment in position.slotPath) {
    final children = slot.children;
    var childIndex = -1;
    for (var i = 0; i < children.length; i++) {
      if (children[i].id == segment.nodeId) {
        childIndex = i;
        break;
      }
    }
    if (childIndex < 0) return null;
    final slots = children[childIndex].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) {
      return null;
    }
    childIndices.add(childIndex);
    slotIndices.add(segment.slotIndex);
    slot = slots[segment.slotIndex];
  }
  if (position.offset > slot.length) return null;
  return ResolvedCaret(
    List<int>.unmodifiable(childIndices),
    List<int>.unmodifiable(slotIndices),
    position.offset,
  );
}

/// Returns the first empty slot strictly after [caret] in document order.
///
/// Returns null when [caret] is stale or no placeholder follows it. Walks the
/// slot tree once while carrying each slot's resolved indices, so the search
/// is O(slots × path length) with no full caret-list rebuild and no linear
/// child re-scan per candidate.
MathPosition? nextPlaceholderAfter(MathDocument document, MathPosition caret) {
  final resolved = resolveCaret(document, caret);
  if (resolved == null) return null;

  MathPosition? found;
  void visit(MathSlot slot, List<SlotSegment> path, List<int> childIndices) {
    if (found != null) return;
    if (slot.isEmpty) {
      final start = ResolvedCaret(
        childIndices,
        path.map((segment) => segment.slotIndex).toList(growable: false),
        0,
      );
      if (start.compare(resolved) > 0) {
        found = MathPosition(slotPath: path, offset: 0);
      }
      return;
    }
    final children = slot.children;
    for (var i = 0; i < children.length && found == null; i++) {
      final node = children[i];
      final slots = node.slots;
      for (var s = 0; s < slots.length && found == null; s++) {
        visit(
          slots[s],
          <SlotSegment>[...path, SlotSegment(node.id, s)],
          <int>[...childIndices, i],
        );
      }
    }
  }

  visit(document.root, const <SlotSegment>[], const <int>[]);
  return found;
}

/// Compares two carets in document order without building the caret list.
///
/// Returns a negative number when [a] precedes [b], zero when equal, and a
/// positive number when [a] follows [b].
int compareCaretPositions(
  MathDocument document,
  MathPosition a,
  MathPosition b,
) {
  if (a == b) return 0;
  return _compareInSlot(
    document.root,
    a.slotPath,
    a.offset,
    b.slotPath,
    b.offset,
  );
}

int _compareInSlot(
  MathSlot slot,
  List<SlotSegment> pathA,
  int offsetA,
  List<SlotSegment> pathB,
  int offsetB,
) {
  final limit = pathA.length < pathB.length ? pathA.length : pathB.length;
  var prefix = 0;
  while (prefix < limit && pathA[prefix] == pathB[prefix]) {
    prefix++;
  }
  // Descend to the slot addressed by the common prefix before comparing the
  // first diverging segment against its children.
  var current = slot;
  for (var i = 0; i < prefix; i++) {
    final segment = pathA[i];
    final node = current.children[childIndexInSlot(current, segment.nodeId)];
    current = node.slots[segment.slotIndex];
  }
  final relativeA = pathA.sublist(prefix);
  final relativeB = pathB.sublist(prefix);
  final keyA = relativeA.isEmpty
      ? offsetA
      : childIndexInSlot(current, relativeA.first.nodeId);
  final keyB = relativeB.isEmpty
      ? offsetB
      : childIndexInSlot(current, relativeB.first.nodeId);
  if (keyA != keyB) return keyA < keyB ? -1 : 1;
  if (relativeA.isEmpty && relativeB.isEmpty) return 0;
  if (relativeA.isEmpty) return -1;
  if (relativeB.isEmpty) return 1;
  final slotA = relativeA.first.slotIndex;
  final slotB = relativeB.first.slotIndex;
  if (slotA != slotB) return slotA < slotB ? -1 : 1;
  final child = current.children[keyA];
  return _compareInSlot(
    child.slots[slotA],
    relativeA.sublist(1),
    offsetA,
    relativeB.sublist(1),
    offsetB,
  );
}

/// Returns the direct caret positions of [slot] addressed by [path].
///
/// Descendant slots are not included; there is exactly one position per
/// slot boundary, so an empty slot yields a single position.
List<MathPosition> caretOffsetsInSlot(MathSlot slot, List<SlotSegment> path) =>
    List<MathPosition>.generate(
      slot.length + 1,
      (offset) => MathPosition(slotPath: path, offset: offset),
    );

void _collectSlot(
  MathSlot slot,
  List<SlotSegment> path,
  List<MathPosition> out,
) {
  for (var offset = 0; offset <= slot.length; offset++) {
    out.add(MathPosition(slotPath: path, offset: offset));
    if (offset < slot.length) {
      _collectNode(slot.children[offset], path, out);
    }
  }
}

void _collectNode(
  MathNode node,
  List<SlotSegment> parentPath,
  List<MathPosition> out,
) {
  final slots = node.slots;
  for (var i = 0; i < slots.length; i++) {
    _collectSlot(slots[i], <SlotSegment>[
      ...parentPath,
      SlotSegment(node.id, i),
    ], out);
  }
}
