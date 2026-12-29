import '../model/ast.dart';
import '../model/math_document.dart';
import 'caret_order.dart';
import 'math_position.dart';
import 'slot_path.dart';
import 'slot_segment.dart';

/// Returns candidate carets in the vertically stacked slots near [from].
///
/// Core supplies candidates only: Flutter compares their horizontal
/// positions and picks the nearest one. Rows are returned from
/// top to bottom. Fractions offer numerator/denominator, scripts offer
/// superscript/subscript plus the base caret in the parent slot, and big
/// operators offer upper/lower plus the base caret, and matrices offer the
/// cell in the same column of the row above/below.
List<MathPosition> verticalCandidates(
  MathDocument document,
  MathPosition from, {
  required bool up,
}) {
  final candidates = <MathPosition>[];
  final seen = <MathPosition>{};
  // Never offer a caret back inside the slot we started from.
  List<SlotSegment>? blockedPath = from.slotPath.isEmpty ? null : from.slotPath;

  bool isBlocked(MathPosition position) {
    final blocked = blockedPath;
    if (blocked == null || blocked.isEmpty) return false;
    final path = position.slotPath;
    if (path.length < blocked.length) return false;
    for (var i = 0; i < blocked.length; i++) {
      if (path[i] != blocked[i]) return false;
    }
    return true;
  }

  void addRows(Iterable<_VerticalRow> rows) {
    for (final row in rows) {
      for (final position in row.positions) {
        if (!isBlocked(position) && seen.add(position)) {
          candidates.add(position);
        }
      }
    }
  }

  // Walk the slot path outward. A stacked ancestor above the caret
  // still offers a target when the innermost owner has no candidate rows.
  var path = from.slotPath;
  var offset = from.offset;
  while (true) {
    if (path.isEmpty) {
      final slot = slotAtPath(document, path);
      for (final childIndex in <int>[offset - 1, offset]) {
        if (childIndex < 0 || childIndex >= slot.length) continue;
        final rows = _rowsFor(slot.children[childIndex], path, childIndex);
        addRows(rows.where((row) => up ? row.level < 0 : row.level > 0));
      }
      return candidates;
    }

    final ownerSegment = path.last;
    final parentPath = List<SlotSegment>.unmodifiable(
      path.sublist(0, path.length - 1),
    );
    final parentSlot = slotAtPath(document, parentPath);
    final childIndex = childIndexInSlot(parentSlot, ownerSegment.nodeId);
    if (childIndex < 0) return candidates;
    final child = parentSlot.children[childIndex];
    if (child is MatrixNode) {
      return _matrixRowCandidates(
        child,
        parentPath,
        ownerSegment.slotIndex,
        up: up,
      );
    }
    final rows = _rowsFor(child, parentPath, childIndex);
    final currentRow = rows.cast<_VerticalRow?>().firstWhere(
      (row) => row?.slotIndex == ownerSegment.slotIndex,
      orElse: () => null,
    );
    if (currentRow != null) {
      addRows(
        rows.where(
          (row) =>
              up ? row.level < currentRow.level : row.level > currentRow.level,
        ),
      );
      if (candidates.isNotEmpty) return candidates;
    }

    // Step out to the parent slot, just after the owner node.
    path = parentPath;
    offset = childIndex + 1;
  }
}

/// Returns the carets of the cell in the same column of the next row up or
/// down from the cell addressed by [cellIndex].
///
/// The target column is clamped to the length of a shorter (ragged) row, so a
/// caret always lands on a real cell. Returns an empty list at the matrix's top
/// or bottom edge.
List<MathPosition> _matrixRowCandidates(
  MatrixNode matrix,
  List<SlotSegment> parentPath,
  int cellIndex, {
  required bool up,
}) {
  var remaining = cellIndex;
  var currentRow = -1;
  var currentCol = -1;
  for (var r = 0; r < matrix.rows.length; r++) {
    final row = matrix.rows[r];
    if (remaining < row.length) {
      currentRow = r;
      currentCol = remaining;
      break;
    }
    remaining -= row.length;
  }
  if (currentRow < 0) return const <MathPosition>[];

  final targetRow = up ? currentRow - 1 : currentRow + 1;
  if (targetRow < 0 || targetRow >= matrix.rows.length) {
    return const <MathPosition>[];
  }
  final row = matrix.rows[targetRow];
  final targetCol = currentCol < row.length ? currentCol : row.length - 1;
  if (targetCol < 0) return const <MathPosition>[];

  var flattened = 0;
  for (var r = 0; r < targetRow; r++) {
    flattened += matrix.rows[r].length;
  }
  flattened += targetCol;
  return caretOffsetsInSlot(row[targetCol], <SlotSegment>[
    ...parentPath,
    SlotSegment(matrix.id, flattened),
  ]);
}

class _VerticalRow {
  const _VerticalRow(this.level, this.positions, this.slotIndex);

  /// -1 is above the base level, 0 is the base, and 1 is below it.
  final int level;

  /// Carets in this row, ordered left to right.
  final List<MathPosition> positions;

  /// The slot index this row renders, or null for a parent-slot base row.
  final int? slotIndex;
}

List<_VerticalRow> _rowsFor(
  MathNode node,
  List<SlotSegment> parentPath,
  int childIndex,
) {
  final base = <MathPosition>[
    MathPosition(slotPath: parentPath, offset: childIndex),
  ];

  List<MathPosition> positionsInSlot(int slotIndex, MathSlot? slot) {
    if (slot == null) return const <MathPosition>[];
    return caretOffsetsInSlot(slot, <SlotSegment>[
      ...parentPath,
      SlotSegment(node.id, slotIndex),
    ]);
  }

  if (node is FractionNode) {
    return <_VerticalRow>[
      _VerticalRow(-1, positionsInSlot(0, node.numerator), 0),
      _VerticalRow(1, positionsInSlot(1, node.denominator), 1),
    ];
  }
  if (node is ScriptNode) {
    final subscriptIndex = node.superscript == null ? 0 : 1;
    return <_VerticalRow>[
      if (node.superscript != null)
        _VerticalRow(-1, positionsInSlot(0, node.superscript), 0),
      _VerticalRow(0, base, null),
      if (node.subscript != null)
        _VerticalRow(
          1,
          positionsInSlot(subscriptIndex, node.subscript),
          subscriptIndex,
        ),
    ];
  }
  if (node is BigOpNode) {
    // Navigation order is lower then upper, visual order is upper first.
    final upperIndex = node.lower == null ? 0 : 1;
    return <_VerticalRow>[
      if (node.upper != null)
        _VerticalRow(-1, positionsInSlot(upperIndex, node.upper), upperIndex),
      _VerticalRow(0, base, null),
      if (node.lower != null)
        _VerticalRow(1, positionsInSlot(0, node.lower), 0),
    ];
  }
  return const <_VerticalRow>[];
}
