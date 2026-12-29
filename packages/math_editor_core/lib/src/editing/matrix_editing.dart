/// Pure editing operations for [MatrixNode] grids.
///
/// Every function takes an immutable [EditorState] and returns a new one; the
/// input is never mutated. Structural row/column edits locate the matrix from
/// the normalized selection extent; cell navigation keeps using the raw active
/// extent. Rows and columns keep at least one cell, which keeps every slot
/// addressable.
library;

import 'package:meta/meta.dart';

import '../model/fallback_ids.dart' show fallbackIdGenerator;
import '../model/ast.dart';
import '../model/id_generator.dart';
import '../model/math_document.dart';
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_segment.dart';
import 'editor_actions.dart';
import 'editor_state.dart';

/// The matrix containing the caret and the cell it occupies.
@immutable
final class MatrixLocation {
  /// Creates a location descriptor.
  const MatrixLocation({
    required this.matrix,
    required this.parentPath,
    required this.cellIndex,
    required this.row,
    required this.column,
  });

  /// The matrix node found on the caret's slot path.
  final MatrixNode matrix;

  /// Path to the slot whose child list contains [matrix].
  final List<SlotSegment> parentPath;

  /// Flattened, row-major index of the current cell.
  final int cellIndex;

  /// Zero-based row of the current cell.
  final int row;

  /// Zero-based column of the current cell.
  final int column;
}

/// Stateless collection of pure matrix-grid edit operations.
abstract final class MatrixEditing {
  /// Inserts a fresh [rows]×[cols] matrix of [environment] at the caret.
  ///
  /// Counts are clamped to at least one so the node always has editable cells.
  /// The caret is placed at the start of the first cell. Ids come from [ids],
  /// or the default generator when omitted.
  static EditorState insertMatrix(
    EditorState state,
    String environment,
    int rows,
    int cols, {
    IdGenerator? ids,
  }) {
    final rowCount = rows < 1 ? 1 : rows;
    final colCount = cols < 1 ? 1 : cols;
    final cellRows = List<List<MathSlot>>.generate(
      rowCount,
      (_) => List<MathSlot>.generate(colCount, (_) => MathSlot.empty),
    );
    final matrix = MatrixNode(
      id: (ids ?? fallbackIdGenerator(state.document)).next(),
      environment: environment,
      rows: cellRows,
    );
    final inserted = EditorActions.insertNode(state, matrix);
    final path = <SlotSegment>[
      ...inserted.selection.extent.slotPath,
      SlotSegment(matrix.id, 0),
    ];
    return EditorState(
      document: inserted.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: 0),
      ),
    );
  }

  /// Finds the matrix containing the raw active extent, or null when the
  /// extent is outside any matrix.
  ///
  /// Cell navigation uses this active-end view. Structural row/column edits
  /// normalize the selection before calling this method.
  static MatrixLocation? locate(EditorState state) {
    final path = state.selection.extent.slotPath;
    MatrixLocation? found;
    var slot = state.document.root;
    for (var i = 0; i < path.length; i++) {
      final segment = path[i];
      final childIndex = slot.children.indexWhere(
        (node) => node.id == segment.nodeId,
      );
      if (childIndex < 0) return null;
      final node = slot.children[childIndex];
      if (node is MatrixNode) {
        if (segment.slotIndex < 0 || segment.slotIndex >= node.slots.length) {
          return null;
        }
        final position = _rowColumn(node.rows, segment.slotIndex);
        // Keep walking — a matrix nested in a cell must win over
        // the outer grid, so remember the innermost match found so far.
        found = MatrixLocation(
          matrix: node,
          parentPath: List<SlotSegment>.unmodifiable(path.sublist(0, i)),
          cellIndex: segment.slotIndex,
          row: position.$1,
          column: position.$2,
        );
        slot = node.slots[segment.slotIndex];
        continue;
      }
      final childSlots = node.slots;
      if (segment.slotIndex < 0 || segment.slotIndex >= childSlots.length) {
        return null;
      }
      slot = childSlots[segment.slotIndex];
    }
    return found;
  }

  /// Adds an empty row directly below the caret's row.
  ///
  /// The new row has as many cells as the widest existing row; the caret moves
  /// into its first cell. No-op when the caret is outside a matrix.
  static EditorState addRow(EditorState state) {
    final location = _locateNormalizedSelection(state);
    if (location == null) return state;
    final matrix = location.matrix;
    final colCount = _maxColumns(matrix.rows);
    final insertAt = location.row + 1;
    final newRows = <List<MathSlot>>[...matrix.rows];
    newRows.insert(
      insertAt,
      List<MathSlot>.generate(colCount, (_) => MathSlot.empty),
    );
    return _withMatrix(
      state,
      location,
      _copyOf(matrix, newRows),
      _cellIndex(newRows, insertAt, 0),
    );
  }

  /// Removes the caret's row, or does nothing when it is the only row.
  ///
  /// The caret lands on the closest cell in the remaining grid.
  static EditorState removeRow(EditorState state) {
    final location = _locateNormalizedSelection(state);
    if (location == null || location.matrix.rows.length <= 1) return state;
    final newRows = <List<MathSlot>>[...location.matrix.rows]
      ..removeAt(location.row);
    final targetRow = location.row < newRows.length
        ? location.row
        : newRows.length - 1;
    final cell = _nearestCell(newRows, targetRow, location.column);
    return _withMatrix(
      state,
      location,
      _copyOf(location.matrix, newRows),
      cell,
    );
  }

  /// Adds an empty cell to every row, directly right of the caret's column.
  ///
  /// Ragged rows insert at their own end when they are shorter. The caret moves
  /// into the new cell of its row.
  static EditorState addColumn(EditorState state) {
    final location = _locateNormalizedSelection(state);
    if (location == null) return state;
    final matrix = location.matrix;
    final newRows = <List<MathSlot>>[];
    for (final row in matrix.rows) {
      final insertAt = location.column < row.length
          ? location.column + 1
          : row.length;
      newRows.add(
        List<MathSlot>.unmodifiable(
          List<MathSlot>.of(row)..insert(insertAt, MathSlot.empty),
        ),
      );
    }
    return _withMatrix(
      state,
      location,
      _copyOf(matrix, newRows),
      _cellIndex(newRows, location.row, location.column + 1),
    );
  }

  /// Removes the caret's column from every row that can spare a cell.
  ///
  /// Rows with a single cell keep it, so the matrix never becomes empty. A
  /// one-column matrix is left untouched.
  static EditorState removeColumn(EditorState state) {
    final location = _locateNormalizedSelection(state);
    if (location == null || _maxColumns(location.matrix.rows) <= 1) {
      return state;
    }
    final newRows = <List<MathSlot>>[];
    for (final row in location.matrix.rows) {
      if (location.column < row.length && row.length > 1) {
        newRows.add(
          List<MathSlot>.unmodifiable(
            List<MathSlot>.of(row)..removeAt(location.column),
          ),
        );
      } else {
        newRows.add(row);
      }
    }
    final newColumn = location.column < _maxColumns(newRows)
        ? location.column
        : _maxColumns(newRows) - 1;
    return _withMatrix(
      state,
      location,
      _copyOf(location.matrix, newRows),
      _nearestCell(newRows, location.row, newColumn),
    );
  }

  /// Appends fresh placeholder row/column to the matrix containing the
  /// caret when its last row/column already holds content.
  ///
  /// The placeholder is what a host with the auto-grow matrix policy
  /// keeps below/right of the edited area: typing in the grid's last row
  /// grows one empty row, and typing in its last column grows one empty
  /// column (every row gains a cell),
  /// so there is always a fresh cell to Tab into. `cases` grows rows
  /// only. Growth is gated on the caret cell itself: the placeholder
  /// row appears only when the caret is in the last row (which already
  /// holds content), the column only when it is in the last column —
  /// edits elsewhere in the grid never grow it. A new column shifts the
  /// row-major index of every cell below the first row, so both selection
  /// endpoints are remapped to the same cell in the grown grid. No-op
  /// outside a matrix, or when the trailing row/column is still empty.
  static EditorState ensurePlaceholders(EditorState state) {
    final location = locate(state);
    if (location == null) return state;
    final matrix = location.matrix;
    final rows = <List<MathSlot>>[
      for (final row in matrix.rows) List<MathSlot>.of(row),
    ];
    var changed = false;
    if (matrix.environment != 'cases') {
      final maxCols = _maxColumns(rows);
      if (maxCols > 0 &&
          location.column == maxCols - 1 &&
          _columnHasContent(rows, maxCols - 1)) {
        for (final row in rows) {
          row.add(MathSlot.empty);
        }
        changed = true;
      }
    }
    if (location.row == rows.length - 1 &&
        rows.isNotEmpty &&
        rows.last.any((cell) => !cell.isEmpty)) {
      rows.add(
        List<MathSlot>.generate(_maxColumns(rows), (_) => MathSlot.empty),
      );
      changed = true;
    }
    if (!changed) return state;
    return _withRemappedSelection(
      _replaceMatrixDocument(state, location, _copyOf(matrix, rows)),
      matrix.id,
      matrix.rows,
      rows,
    );
  }

  /// Prunes trailing empty rows/columns from the matrix with [matrixId]
  /// in [state]'s document.
  ///
  /// Used by the controller when the caret leaves a matrix under the
  /// auto-grow matrix policy. Selection endpoints inside the matrix are
  /// remapped onto surviving cells (same cell when it survives at a
  /// shifted index, nearest surviving cell otherwise), so a selection
  /// can never be stranded in a pruned cell. Returns [state] unchanged
  /// when the matrix is unknown or already tight.
  static EditorState pruneMatrixById(EditorState state, String matrixId) {
    MatrixNode? target;
    List<SlotSegment>? parentPath;
    void visit(MathSlot slot, List<SlotSegment> path) {
      if (target != null) return;
      for (final child in slot.children) {
        if (child.id == matrixId && child is MatrixNode) {
          target = child;
          parentPath = path;
          return;
        }
        final slots = child.slots;
        for (var s = 0; s < slots.length; s++) {
          visit(slots[s], <SlotSegment>[...path, SlotSegment(child.id, s)]);
        }
      }
    }

    visit(state.document.root, const <SlotSegment>[]);
    final matrix = target;
    final locationPath = parentPath;
    if (matrix == null || locationPath == null) return state;
    final rows = _prunedRows(matrix);
    if (rows == null) return state;
    final location = MatrixLocation(
      matrix: matrix,
      parentPath: locationPath,
      cellIndex: 0,
      row: 0,
      column: 0,
    );
    final replaced = _replaceMatrixDocument(
      state,
      location,
      _copyOf(matrix, rows),
    );
    return _withRemappedSelection(replaced, matrixId, matrix.rows, rows);
  }

  /// Moves both selection endpoints of [state] to the cells they were in
  /// before the grid of [matrixId] changed from [oldRows] to [newRows].
  static EditorState _withRemappedSelection(
    EditorState state,
    String matrixId,
    List<List<MathSlot>> oldRows,
    List<List<MathSlot>> newRows,
  ) => EditorState(
    document: state.document,
    selection: MathSelection(
      base: _remapCell(state.selection.base, matrixId, oldRows, newRows),
      extent: _remapCell(state.selection.extent, matrixId, oldRows, newRows),
    ),
  );

  /// Remaps [position] after the trailing rows or columns of [matrixId]
  /// were pruned or grown, changing its grid from [oldRows] to [newRows].
  ///
  /// Positions outside the matrix pass through. A position in a
  /// surviving cell keeps its deeper path and offset at the cell's new
  /// index; a position in a pruned cell clamps to the nearest surviving
  /// cell's start.
  static MathPosition _remapCell(
    MathPosition position,
    String matrixId,
    List<List<MathSlot>> oldRows,
    List<List<MathSlot>> newRows,
  ) {
    final path = position.slotPath;
    final index = path.indexWhere((segment) => segment.nodeId == matrixId);
    if (index < 0) return position;
    final segment = path[index];
    final (oldRow, oldColumn) = _rowColumn(oldRows, segment.slotIndex);
    final row = oldRow.clamp(0, newRows.length - 1);
    var column = oldColumn;
    final rowLength = newRows[row].length;
    if (column >= rowLength) column = rowLength - 1;
    final newIndex = _cellIndex(newRows, row, column);
    if (row == oldRow && column == oldColumn && newIndex == segment.slotIndex) {
      return position;
    }
    final prefix = <SlotSegment>[
      ...path.sublist(0, index),
      SlotSegment(segment.nodeId, newIndex),
    ];
    if (row == oldRow && column == oldColumn) {
      return MathPosition(
        slotPath: <SlotSegment>[...prefix, ...path.sublist(index + 1)],
        offset: position.offset,
      );
    }
    return MathPosition(slotPath: prefix, offset: 0);
  }

  static List<List<MathSlot>>? _prunedRows(MatrixNode matrix) {
    final rows = <List<MathSlot>>[
      for (final row in matrix.rows) List<MathSlot>.of(row),
    ];
    var changed = false;
    while (rows.length > 1 && rows.last.every((cell) => cell.isEmpty)) {
      rows.removeLast();
      changed = true;
    }
    if (matrix.environment != 'cases') {
      var maxCols = _maxColumns(rows);
      while (maxCols > 1 && _columnIsEmpty(rows, maxCols - 1)) {
        for (final row in rows) {
          if (row.length == maxCols) row.removeLast();
        }
        maxCols--;
        changed = true;
      }
    }
    if (!changed) return null;
    return <List<MathSlot>>[
      for (final row in rows) List<MathSlot>.unmodifiable(row),
    ];
  }

  static bool _columnHasContent(List<List<MathSlot>> rows, int column) {
    for (final row in rows) {
      if (column < row.length && !row[column].isEmpty) return true;
    }
    return false;
  }

  static bool _columnIsEmpty(List<List<MathSlot>> rows, int column) =>
      !_columnHasContent(rows, column);

  static EditorState _replaceMatrixDocument(
    EditorState state,
    MatrixLocation location,
    MatrixNode matrix,
  ) => EditorState(
    document: MathDocument(
      root: _replaceNode(
        location.parentPath,
        location.matrix.id,
        matrix,
        state.document.root,
      ),
    ),
    selection: state.selection,
  );

  /// Duplicates the caret's row directly below it with fresh node ids.
  ///
  /// Every node in the copied cells is reminted via [MathNode.withId], so
  /// the copy shares no ids with the original. The caret moves
  /// to the first cell of the copy. No-op outside a matrix.
  static EditorState duplicateRow(EditorState state, {IdGenerator? ids}) {
    final location = _locateNormalizedSelection(state);
    if (location == null) return state;
    final generator = ids ?? fallbackIdGenerator(state.document);
    final matrix = location.matrix;
    final newRows = <List<MathSlot>>[...matrix.rows];
    newRows.insert(location.row + 1, [
      for (final cell in matrix.rows[location.row])
        _cloneSlotWithNewIds(cell, generator),
    ]);
    return _withMatrix(
      state,
      location,
      _copyOf(matrix, newRows),
      _cellIndex(newRows, location.row + 1, 0),
    );
  }

  /// Duplicates the caret's column directly right of it with fresh ids.
  ///
  /// Each row gains a reminted copy of its cell in the caret's column;
  /// ragged rows shorter than the column gain an empty cell at their end.
  /// The caret moves to the copy in its own row. No-op outside a matrix.
  static EditorState duplicateColumn(EditorState state, {IdGenerator? ids}) {
    final location = _locateNormalizedSelection(state);
    if (location == null) return state;
    final generator = ids ?? fallbackIdGenerator(state.document);
    final matrix = location.matrix;
    final newRows = <List<MathSlot>>[];
    for (final row in matrix.rows) {
      final copy = List<MathSlot>.of(row);
      if (location.column < row.length) {
        copy.insert(
          location.column + 1,
          _cloneSlotWithNewIds(row[location.column], generator),
        );
      } else {
        copy.add(MathSlot.empty);
      }
      newRows.add(List<MathSlot>.unmodifiable(copy));
    }
    return _withMatrix(
      state,
      location,
      _copyOf(matrix, newRows),
      _cellIndex(newRows, location.row, location.column + 1),
    );
  }

  static MathSlot _cloneSlotWithNewIds(MathSlot slot, IdGenerator generator) =>
      MathSlot([
        for (final child in slot.children)
          _cloneNodeWithNewIds(child, generator),
      ]);

  static MathNode _cloneNodeWithNewIds(MathNode node, IdGenerator generator) {
    var result = node.withId(generator.next());
    for (var s = 0; s < node.slots.length; s++) {
      result = result.withSlot(
        s,
        _cloneSlotWithNewIds(node.slots[s], generator),
      );
    }
    return result;
  }

  /// Moves the caret to the start of the next cell in row-major order.
  ///
  /// Returns [state] unchanged at the end of the grid or outside a matrix.
  static EditorState nextCell(EditorState state) {
    final location = locate(state);
    if (location == null) return state;
    return _jumpToCell(state, location, location.cellIndex + 1);
  }

  /// Moves the caret to the start of the previous cell in row-major order.
  ///
  /// Returns [state] unchanged at the start of the grid or outside a matrix.
  static EditorState previousCell(EditorState state) {
    final location = locate(state);
    if (location == null) return state;
    return _jumpToCell(state, location, location.cellIndex - 1);
  }

  static EditorState _jumpToCell(
    EditorState state,
    MatrixLocation location,
    int cellIndex,
  ) {
    if (cellIndex < 0 || cellIndex >= location.matrix.slots.length) {
      return state;
    }
    final path = <SlotSegment>[
      ...location.parentPath,
      SlotSegment(location.matrix.id, cellIndex),
    ];
    return EditorState(
      document: state.document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: 0),
      ),
    );
  }

  static EditorState _withMatrix(
    EditorState state,
    MatrixLocation location,
    MatrixNode matrix,
    int cellIndex,
  ) {
    final document = MathDocument(
      root: _replaceNode(
        location.parentPath,
        location.matrix.id,
        matrix,
        state.document.root,
      ),
    );
    final path = <SlotSegment>[
      ...location.parentPath,
      SlotSegment(matrix.id, cellIndex),
    ];
    return EditorState(
      document: document,
      selection: MathSelection.collapsed(
        MathPosition(slotPath: path, offset: 0),
      ),
    );
  }

  static MathSlot _replaceNode(
    List<SlotSegment> path,
    String nodeId,
    MathNode replacement,
    MathSlot slot,
  ) {
    if (path.isEmpty) {
      final index = slot.children.indexWhere((node) => node.id == nodeId);
      if (index < 0) return slot;
      return slot.replaceRange(index, index + 1, <MathNode>[replacement]);
    }
    final segment = path.first;
    final index = slot.children.indexWhere((node) => node.id == segment.nodeId);
    if (index < 0) return slot;
    final child = slot.children[index];
    final childSlots = child.slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= childSlots.length) {
      return slot;
    }
    final newChildSlot = _replaceNode(
      path.sublist(1),
      nodeId,
      replacement,
      childSlots[segment.slotIndex],
    );
    final newChild = child.withSlot(segment.slotIndex, newChildSlot);
    return slot.replaceRange(index, index + 1, <MathNode>[newChild]);
  }

  static MatrixNode _copyOf(MatrixNode matrix, List<List<MathSlot>> rows) =>
      MatrixNode(id: matrix.id, environment: matrix.environment, rows: rows);

  static int _maxColumns(List<List<MathSlot>> rows) =>
      rows.fold<int>(0, (max, row) => row.length > max ? row.length : max);

  static (int, int) _rowColumn(List<List<MathSlot>> rows, int cellIndex) {
    var remaining = cellIndex;
    for (var r = 0; r < rows.length; r++) {
      if (remaining < rows[r].length) return (r, remaining);
      remaining -= rows[r].length;
    }
    return (rows.length - 1, 0);
  }

  static int _cellIndex(List<List<MathSlot>> rows, int row, int column) {
    var index = 0;
    for (var r = 0; r < row && r < rows.length; r++) {
      index += rows[r].length;
    }
    return index + column;
  }

  static int _nearestCell(List<List<MathSlot>> rows, int row, int column) {
    var target = row < 0 ? 0 : (row >= rows.length ? rows.length - 1 : row);
    for (; target >= 0; target--) {
      if (rows[target].isNotEmpty) {
        final columnIndex = column < rows[target].length
            ? column
            : rows[target].length - 1;
        return _cellIndex(rows, target, columnIndex);
      }
    }
    return 0;
  }
}

/// Locates a structural edit's matrix from the normalized effective extent.
MatrixLocation? _locateNormalizedSelection(EditorState state) =>
    MatrixEditing.locate(
      EditorState(
        document: state.document,
        selection: state.selection.normalized(state.document),
      ),
    );
