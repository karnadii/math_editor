/// Snapshot history with time-based coalescing.
library;

import 'editor_state.dart';

/// Stores `EditorState` snapshots so edits can be undone and redone.
///
/// The stack keeps the state that existed *before* each edit. Undo returns the
/// most recent such state and moves the current state onto the redo stack; redo
/// reverses that. Consecutive coalescible pushes (typing single characters)
/// within [coalesceWindow] collapse into one undo entry, so a word is undone in
/// one step. The input layer drives the coalescing policy; this class provides
/// the snapshot semantics.
final class UndoStack {
  /// Bounded history depth: unbounded snapshots leak memory.
  static const int maxDepth = 200;

  /// Creates an empty history.
  ///
  /// [clock] is injectable so coalescing can be tested deterministically; it
  /// defaults to [DateTime.now].
  UndoStack({
    this.coalesceWindow = const Duration(milliseconds: 500),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// The maximum gap between two coalescible pushes that still merge.
  final Duration coalesceWindow;

  final DateTime Function() _clock;
  final List<EditorState> _undo = <EditorState>[];
  final List<EditorState> _redo = <EditorState>[];
  DateTime? _groupStart;
  bool _lastPushWasCoalescible = false;

  /// Whether there is a state to undo.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether there is a state to redo.
  bool get canRedo => _redo.isNotEmpty;

  /// The exact number of undoable snapshots currently held.
  ///
  /// Exposed so coalescing can be asserted precisely in tests.
  int get undoDepth => _undo.length;

  /// The exact number of redoable snapshots currently held.
  int get redoDepth => _redo.length;

  /// Records [before] as the state to return to when undoing this edit.
  ///
  /// When [coalescible] is true for this and the previous push, and the two
  /// pushes fall within [coalesceWindow], the new snapshot is dropped so the
  /// earlier one remains the single undo point for the run of edits. Any edit
  /// clears the redo stack, like a normal text editor's history.
  void push(EditorState before, {bool coalescible = false}) {
    final now = _clock();
    // Anchor the window to the *first* push of a group. Comparing
    // consecutive pushes let a slow stream of keys coalesce indefinitely.
    final canCoalesce =
        coalescible &&
        _lastPushWasCoalescible &&
        _groupStart != null &&
        _undo.isNotEmpty &&
        now.difference(_groupStart!) <= coalesceWindow;
    if (canCoalesce) {
      _lastPushWasCoalescible = true;
    } else {
      _undo.add(before);
      _groupStart = now;
      _lastPushWasCoalescible = coalescible;
      while (_undo.length > maxDepth) {
        _undo.removeAt(0);
      }
    }
    _redo.clear();
  }

  /// Restores the most recent snapshot, returning [current] to the redo stack.
  ///
  /// Returns `null` when there is nothing to undo, leaving history untouched.
  EditorState? undo(EditorState current) {
    if (_undo.isEmpty) return null;
    _redo.add(current);
    _resetCoalescing();
    return _undo.removeLast();
  }

  /// Reapplies the most recently undone state, saving [current] for undo.
  ///
  /// Returns `null` when there is nothing to redo, leaving history untouched.
  EditorState? redo(EditorState current) {
    if (_redo.isEmpty) return null;
    _undo.add(current);
    _resetCoalescing();
    return _redo.removeLast();
  }

  /// Empties both stacks and any pending coalescing window.
  void clear() {
    _undo.clear();
    _redo.clear();
    _resetCoalescing();
  }

  void _resetCoalescing() {
    _groupStart = null;
    _lastPushWasCoalescible = false;
  }
}
