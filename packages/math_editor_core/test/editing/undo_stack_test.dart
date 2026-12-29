import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show UndoStack;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _state(int marker) => EditorState(
  document: mathDocumentFromLatex('$marker', ids: SequentialIdGenerator()),
  selection: MathSelection.collapsed(MathPosition(offset: 1)),
);

/// An editor state with a distinct document *and* caret for each step.
EditorState _step(String latex, int offset) => EditorState(
  document: mathDocumentFromLatex(latex, ids: SequentialIdGenerator()),
  selection: MathSelection.collapsed(MathPosition(offset: offset)),
);

/// A deterministic `DateTime Function()` whose time only moves when told.
final class _FakeClock {
  _FakeClock(this._now);

  DateTime _now;

  DateTime get now => _now;

  void advance(Duration by) => _now = _now.add(by);

  DateTime call() => _now;
}

void main() {
  group('UndoStack', () {
    test(
      'undo restores the pushed snapshot and redo reapplies the current',
      () {
        var now = DateTime(2026);
        final stack = UndoStack(clock: () => now);
        final before = _state(1);
        final after = _state(2);

        check(stack.canUndo).isFalse;
        check(stack.canRedo).isFalse;
        check(stack.undo(after)).isNull;
        check(stack.redo(after)).isNull;

        stack.push(before);
        check(stack.canUndo).isTrue;
        check(stack.undo(after)).equals(before);
        check(stack.canUndo).isFalse;
        check(stack.canRedo).isTrue;
        check(stack.redo(after)).equals(after);
        check(stack.canUndo).isTrue;
        check(stack.canRedo).isFalse;
      },
    );

    test('two coalescible pushes within the window keep one undo point', () {
      var now = DateTime(2026);
      final stack = UndoStack(clock: () => now);
      final first = _state(1);
      final second = _state(2);
      final current = _state(3);

      stack.push(first, coalescible: true);
      now = now.add(const Duration(milliseconds: 200));
      stack.push(second, coalescible: true);

      check(stack.undo(current)).equals(first);
      check(stack.canUndo).isFalse;
    });

    test('pushes outside the window are separate undo points', () {
      var now = DateTime(2026);
      final stack = UndoStack(clock: () => now);
      final first = _state(1);
      final second = _state(2);
      final current = _state(3);

      stack.push(first, coalescible: true);
      now = now.add(stack.coalesceWindow + const Duration(milliseconds: 1));
      stack.push(second, coalescible: true);

      check(stack.undo(current)).equals(second);
      check(stack.undo(first)).equals(first);
      check(stack.canUndo).isFalse;
    });

    test('a non-coalescible push starts a new undo point', () {
      var now = DateTime(2026);
      final stack = UndoStack(clock: () => now);
      final first = _state(1);
      final second = _state(2);
      final current = _state(3);

      stack.push(first);
      now = now.add(const Duration(milliseconds: 100));
      stack.push(second, coalescible: true);

      check(stack.undo(current)).equals(second);
      check(stack.undo(first)).equals(first);
    });

    test('a new edit clears the redo stack', () {
      var now = DateTime(2026);
      final stack = UndoStack(clock: () => now);
      final before = _state(1);
      final current = _state(2);

      stack.push(before);
      stack.undo(current);
      check(stack.canRedo).isTrue;
      stack.push(_state(3));
      check(stack.canRedo).isFalse;
    });

    test('clear empties both stacks', () {
      final stack = UndoStack(clock: () => DateTime(2026));
      stack.push(_state(1));
      stack.undo(_state(2));
      stack.clear();
      check(stack.canUndo).isFalse;
      check(stack.canRedo).isFalse;
    });

    test('a run of single-character inserts is one undo entry', () {
      final clock = _FakeClock(DateTime(2026));
      final stack = UndoStack(clock: clock.call);
      final empty = _step('', 0);
      final a = _step('a', 1);
      final ab = _step('ab', 2);
      final abc = _step('abc', 3);

      check(stack.undoDepth).equals(0);
      stack.push(empty, coalescible: true); // t = 0 ms
      check(stack.undoDepth).equals(1);

      clock.advance(const Duration(milliseconds: 100)); // t = 100 ms
      stack.push(a, coalescible: true);
      check(stack.undoDepth).equals(1);

      clock.advance(const Duration(milliseconds: 100)); // t = 200 ms
      stack.push(ab, coalescible: true);
      check(stack.undoDepth).equals(1);
      check(stack.redoDepth).equals(0);

      // One undo restores the whole run, including the caret at offset 0.
      check(stack.undo(abc)).equals(empty);
      check(stack.undoDepth).equals(0);
      check(stack.redoDepth).equals(1);
      check(stack.redo(abc)).equals(abc);
      check(stack.undoDepth).equals(1);
      check(stack.redoDepth).equals(0);
    });

    test('exactly the window coalesces; one millisecond more does not', () {
      final clock = _FakeClock(DateTime(2026));
      final stack = UndoStack(clock: clock.call);
      final s0 = _step('a', 1);
      final s1 = _step('ab', 2);
      final s2 = _step('abc', 3);
      final current = _step('abcd', 4);

      stack.push(s0, coalescible: true); // t = 0 ms
      clock.advance(const Duration(milliseconds: 500)); // t = 500 ms
      stack.push(s1, coalescible: true); // gap = 500 ms → coalesces
      check(stack.undoDepth).equals(1);

      clock.advance(const Duration(milliseconds: 501)); // t = 1001 ms
      stack.push(s2, coalescible: true); // gap = 501 ms → new entry
      check(stack.undoDepth).equals(2);

      check(stack.undo(current)).equals(s2);
      check(stack.undo(s2)).equals(s0);
      check(stack.undoDepth).equals(0);
    });

    test('a non-coalescible edit splits a coalescing run', () {
      final clock = _FakeClock(DateTime(2026));
      final stack = UndoStack(clock: clock.call);
      final s0 = _step('a', 1);
      final s1 = _step('ab', 2);
      final s2 = _step('abc', 3);
      final current = _step('abcd', 4);

      stack.push(s0, coalescible: true); // t = 0 ms
      clock.advance(const Duration(milliseconds: 100));
      stack.push(s1, coalescible: false); // non-coalescible: new entry
      check(stack.undoDepth).equals(2);

      clock.advance(const Duration(milliseconds: 100));
      stack.push(s2, coalescible: true); // previous was non-coalescible
      check(stack.undoDepth).equals(3);

      check(stack.undo(current)).equals(s2);
      check(stack.undo(s2)).equals(s1);
      check(stack.undo(s1)).equals(s0);
      check(stack.canUndo).isFalse;
    });

    test('undo and redo restore both document and selection exactly', () {
      final clock = _FakeClock(DateTime(2026));
      final stack = UndoStack(clock: clock.call);
      // The same document with two different carets must be distinguishable.
      final start = EditorState(
        document: mathDocumentFromLatex('ab', ids: SequentialIdGenerator()),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      final moved = EditorState(
        document: start.document,
        selection: MathSelection.collapsed(MathPosition(offset: 2)),
      );

      stack.push(start);
      final restored = stack.undo(moved);
      check(restored).isNotNull;
      check(restored!.document).equals(moved.document);
      check(restored.selection).equals(start.selection);
      check(restored).equals(start);
      check(stack.redo(moved)).equals(moved);
    });
  });
}
