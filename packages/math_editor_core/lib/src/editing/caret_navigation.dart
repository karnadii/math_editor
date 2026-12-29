/// Pure-Dart caret navigation for structural editing.
///
/// Tab keeps its document-order placeholder jumps. When no placeholder remains
/// in the requested direction it leaves the innermost editable structure by one
/// level. Home and End first reach the current slot's edge; pressing the same
/// key again at that edge moves to the parent slot's corresponding edge.
library;

import '../model/ast.dart' show MathSlot;
import '../model/math_document.dart';
import '../selection/caret_order.dart'
    show ResolvedCaret, allCaretPositions, nextPlaceholderAfter, resolveCaret;
import '../selection/math_position.dart';
import '../selection/math_selection.dart';
import '../selection/slot_path.dart';
import '../selection/slot_segment.dart';
import 'editor_state.dart';
import 'smart_input.dart' show TabResult;

/// Stateless structural caret transforms shared by every input surface.
abstract final class CaretNavigation {
  /// Moves to the next empty placeholder, or exits the innermost structure.
  ///
  /// At the root, with no placeholder or structure left, returns [state] so the
  /// Flutter layer can move focus to the next field.
  static EditorState tab(EditorState state) => _tab(state, backward: false);

  /// Like [tab], reporting whether focus should move when no caret can move.
  static TabResult tabWithFocus(EditorState state) {
    final next = tab(state);
    return TabResult(state: next, moveFocusToNextField: next == state);
  }

  /// Moves to the previous empty placeholder, or exits one structure backwards.
  ///
  /// At the root, with no placeholder or structure left, returns [state] so the
  /// Flutter layer can move focus to the previous field.
  static EditorState shiftTab(EditorState state) => _tab(state, backward: true);

  /// Like [shiftTab], reporting whether focus should move when nothing moves.
  static TabResult shiftTabWithFocus(EditorState state) {
    final previous = shiftTab(state);
    return TabResult(state: previous, moveFocusToNextField: previous == state);
  }

  /// Moves to the start of the current slot, or its parent's start at the edge.
  ///
  /// With [extend], the raw selection base is retained while the extent moves.
  static EditorState home(EditorState state, {bool extend = false}) =>
      _moveToEdge(state, toStart: true, extend: extend);

  /// Moves to the end of the current slot, or its parent's end at the edge.
  ///
  /// With [extend], the raw selection base is retained while the extent moves.
  static EditorState end(EditorState state, {bool extend = false}) =>
      _moveToEdge(state, toStart: false, extend: extend);

  /// Moves the caret to the very start of the document (Ctrl+Home).
  ///
  /// Unlike [home], this does not stop at slot edges: the target is the
  /// first caret of the whole document. With [extend] the raw selection
  /// base is retained.
  static EditorState moveToDocumentStart(
    EditorState state, {
    bool extend = false,
  }) => _moveToDocumentEdge(state, toStart: true, extend: extend);

  /// Moves the caret to the very end of the document (Ctrl+End).
  ///
  /// The target is the last caret in linear order, however deeply
  /// nested. With [extend] the raw selection base is retained.
  static EditorState moveToDocumentEnd(
    EditorState state, {
    bool extend = false,
  }) => _moveToDocumentEdge(state, toStart: false, extend: extend);

  static EditorState _moveToDocumentEdge(
    EditorState state, {
    required bool toStart,
    required bool extend,
  }) {
    final selection = state.selection;
    if (resolveCaret(state.document, selection.base) == null ||
        resolveCaret(state.document, selection.extent) == null) {
      return state;
    }
    final positions = allCaretPositions(state.document);
    if (positions.isEmpty) return state;
    final target = toStart ? positions.first : positions.last;
    if (!extend) {
      if (target == selection.extent) return state;
      return _collapsedAt(state, target);
    }
    return EditorState(
      document: state.document,
      selection: MathSelection(base: selection.base, extent: target),
    );
  }

  static EditorState _tab(EditorState state, {required bool backward}) {
    final caret = state.selection.extent;
    final placeholder = backward
        ? _previousPlaceholderBefore(state.document, caret)
        : nextPlaceholderAfter(state.document, caret);
    if (placeholder != null) return _collapsedAt(state, placeholder);

    final path = caret.slotPath;
    if (path.isEmpty || resolveCaret(state.document, caret) == null) {
      return state;
    }
    final parentPath = path.sublist(0, path.length - 1);
    final parentSlot = slotAtPath(state.document, parentPath);
    final segment = path.last;
    final index = parentSlot.children.indexWhere(
      (node) => node.id == segment.nodeId,
    );
    if (index < 0) return state;
    return _collapsedAt(
      state,
      MathPosition(slotPath: parentPath, offset: backward ? index : index + 1),
    );
  }

  static EditorState _moveToEdge(
    EditorState state, {
    required bool toStart,
    required bool extend,
  }) {
    final selection = state.selection;
    // A position left over from an older document is a no-op.
    if (resolveCaret(state.document, selection.base) == null ||
        resolveCaret(state.document, selection.extent) == null) {
      return state;
    }
    final caret = selection.extent;
    final slot = slotAtPath(state.document, caret.slotPath);
    final edge = toStart ? 0 : slot.length;
    var targetPath = caret.slotPath;
    var targetOffset = edge;
    if (caret.offset == edge && caret.slotPath.isNotEmpty) {
      targetPath = caret.slotPath.sublist(0, caret.slotPath.length - 1);
      final parentSlot = slotAtPath(state.document, targetPath);
      targetOffset = toStart ? 0 : parentSlot.length;
    }
    final target = MathPosition(slotPath: targetPath, offset: targetOffset);
    if (!extend) {
      if (target == caret) return state;
      return _collapsedAt(state, target);
    }
    return EditorState(
      document: state.document,
      selection: MathSelection(base: selection.base, extent: target),
    );
  }

  static EditorState _collapsedAt(EditorState state, MathPosition target) =>
      EditorState(
        document: state.document,
        selection: MathSelection.collapsed(target),
      );

  static MathPosition? _previousPlaceholderBefore(
    MathDocument document,
    MathPosition caret,
  ) {
    final resolved = resolveCaret(document, caret);
    if (resolved == null) return null;

    MathPosition? previous;
    void visit(MathSlot slot, List<SlotSegment> path, List<int> childIndices) {
      if (slot.isEmpty) {
        final candidate = ResolvedCaret(
          childIndices,
          path.map((segment) => segment.slotIndex).toList(growable: false),
          0,
        );
        if (candidate.compare(resolved) < 0) {
          previous = MathPosition(slotPath: path, offset: 0);
        }
        return;
      }
      final children = slot.children;
      for (var i = 0; i < children.length; i++) {
        final node = children[i];
        for (var s = 0; s < node.slots.length; s++) {
          visit(
            node.slots[s],
            <SlotSegment>[...path, SlotSegment(node.id, s)],
            <int>[...childIndices, i],
          );
        }
      }
    }

    visit(document.root, const <SlotSegment>[], const <int>[]);
    return previous;
  }
}
