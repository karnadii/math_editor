/// Scripts, big operators and indexed radicals never
/// flatten, empty text nodes are deletable, and unwrapping an empty last slot
/// keeps the caret after the recovered content.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show EditorActions;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import '../property/random_session.dart';

/// Applies [keys] from an empty editor and returns the final state.
EditorState _typed(Iterable<Key> keys) =>
    runKeys(emptyEditor(), keys, SequentialIdGenerator(start: 1000));

/// The LaTeX and caret of [state], used to assert every visible step.
String _state(EditorState state) {
  final caret = state.selection.extent;
  return '${state.document.toLatex()} | '
      '${caret.slotPath.map((s) => s.slotIndex).join('.')}@${caret.offset}';
}

void main() {
  group('scripts, big operators and indexed radicals never unwrap', () {
    test('Delete at the end of the exponent steps out and keeps it', () {
      final state = _typed(const <Key>[Key.x, Key.power, Key.two]);
      check(_state(state)).equals(r'x^2 | 0@1');
      final next = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(next)).equals(r'x^2 | @2');
    });

    test('Delete right after x^2 keeps the exponent', () {
      final state = _typed(const <Key>[Key.x, Key.power, Key.two, Key.right]);
      check(_state(state)).equals(r'x^2 | @2');
      final next = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(next)).equals(r'x^2 | @2');
    });

    test('Backspace in the empty subscript of x^2_ moves to the exponent '
        'end', () {
      final state = _typed(const <Key>[
        Key.x,
        Key.power,
        Key.two,
        Key.right,
        Key.subscript,
      ]);
      final before = state.document.toLatex();
      final next = press(state, Key.backspace, SequentialIdGenerator(start: 1));
      check(next.document.toLatex(), because: _state(state)).equals(before);
      check(next.selection.extent.slotPath.single.slotIndex).equals(0);
      check(next.selection.extent.offset).equals(1);
    });

    test('Backspace at the start of the exponent steps out left', () {
      final state = _typed(const <Key>[Key.x, Key.power, Key.two, Key.left]);
      check(_state(state)).equals(r'x^2 | 0@0');
      final next = press(state, Key.backspace, SequentialIdGenerator(start: 1));
      check(_state(next)).equals(r'x^2 | @1');
    });

    test('Backspace in the empty upper limit of sum_i^ keeps the operator', () {
      var state = decodedAtEnd(r'\sum_{i}^{}');
      final op = state.document.root.children.single as BigOpNode;
      state = at(
        state,
        MathPosition(slotPath: <SlotSegment>[SlotSegment(op.id, 1)], offset: 0),
      );
      final before = state.document.toLatex();
      final next = press(state, Key.backspace, SequentialIdGenerator(start: 1));
      check(next.document.toLatex()).equals(before);
      check(next.selection.extent.slotPath.single.slotIndex).equals(0);
      check(next.selection.extent.offset).equals(1);
    });

    test(
      'Backspace never unwraps an indexed radical degree into the parent',
      () {
        var state = decodedAtEnd(r'a\sqrt[3]{x}');
        final radical = state.document.root.children.last as RadicalNode;
        state = at(
          state,
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(radical.id, 1)],
            offset: 1,
          ),
        );
        state = press(state, Key.backspace, SequentialIdGenerator(start: 1));
        check(_state(state)).equals(r'a\sqrt[3]{} | 1@0');

        state = press(state, Key.backspace, SequentialIdGenerator(start: 1));
        check(_state(state)).equals(r'a\sqrt[3]{} | 0@1');
        state = press(state, Key.backspace, SequentialIdGenerator(start: 1));
        check(_state(state)).equals(r'a\sqrt[]{} | 0@0');
        state = press(state, Key.backspace, SequentialIdGenerator(start: 1));
        check(_state(state)).equals('a | @1');
      },
    );

    test('Delete never unwraps an indexed radical degree into the parent', () {
      var state = decodedAtEnd(r'a\sqrt[3]{}');
      final radical = state.document.root.children.last as RadicalNode;
      state = at(
        state,
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(radical.id, 1)],
          offset: 0,
        ),
      );
      final next = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(next)).equals(r'a\sqrt[3]{} | @2');
    });
  });

  group('an empty text node is deletable', () {
    test('Backspace removes an empty text node, then the preceding atom', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = runKeys(emptyEditor(), const <Key>[Key.y], ids);
      final text = TextNode(id: ids.next(), body: MathSlot.empty);
      state = at(
        EditorActions.insertNode(state, text),
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 0,
        ),
      );
      check(state.document.toLatex()).equals(r'y\text{}');

      state = press(state, Key.backspace, ids);
      check(_state(state)).equals('y | @1');
      state = press(state, Key.backspace, ids);
      check(_state(state)).equals(' | @0');
      // A third press is a no-op: there is no alternating loop.
      final third = press(state, Key.backspace, ids);
      check(_state(third)).equals(_state(state));
    });

    test('Backspace at the start of a non-empty text node steps out before '
        'it', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = runKeys(emptyEditor(), const <Key>[Key.y], ids);
      final text = TextNode(
        id: ids.next(),
        body: MathSlot(<MathNode>[
          SymbolNode(id: ids.next(), value: 'a', kind: SymbolKind.variable),
        ]),
      );
      state = at(
        EditorActions.insertNode(state, text),
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 0,
        ),
      );
      final next = press(state, Key.backspace, ids);
      check(next.document.toLatex()).equals(r'y\text{a}');
      check(_state(next)).equals(r'y\text{a} | @1');
    });

    test('Delete removes an empty text node, then the following atom', () {
      var state = decodedAtEnd(r'\text{}y');
      final text = state.document.root.children.first as TextNode;
      state = at(
        state,
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 0,
        ),
      );
      check(state.document.toLatex()).equals(r'\text{}y');

      state = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(state)).equals('y | @0');
      state = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(state)).equals(' | @0');
    });
  });

  group('unwrapping an empty last slot keeps the caret after the content', () {
    test('12/ Backspace leaves the caret after the recovered digits', () {
      final state = _typed(const <Key>[
        Key.one,
        Key.two,
        Key.fraction,
        Key.backspace,
      ]);
      check(_state(state)).equals('12 | @2');
    });

    test('Delete in the empty denominator of 12/ does the same', () {
      final state = decodedAtEnd(r'\frac{12}{}');
      final fraction = state.document.root.children.single as FractionNode;
      final inSlot = at(
        state,
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
          offset: 0,
        ),
      );
      final next = press(inSlot, Key.delete, SequentialIdGenerator(start: 1));
      check(_state(next)).equals('12 | @2');
    });
  });
}
