/// Parity: Backspace/Delete at structure boundaries.
///
/// Ported from the expected-behaviour probe group C. Every keystroke is
/// applied through the same public core API the editor uses, and each visible
/// intermediate state is asserted: Backspace is "move left, deleting plain
/// characters" and never flattens a non-empty slot into its parent.
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/caret_order.dart'
    show resolveCaret;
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
  group('right after a structure enters its last slot', () {
    test('x^2 Right Backspace Backspace never produces x2', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = emptyEditor();
      final steps = <String>[];
      for (final key in <Key>[
        Key.x,
        Key.power,
        Key.two,
        Key.right,
        Key.backspace,
        Key.backspace,
      ]) {
        state = press(state, key, ids);
        steps.add(_state(state));
      }
      // Entering the slot and deleting `2` are two distinct visible steps.
      check(steps[3]).equals('x^2 | @2');
      check(steps[4]).equals('x^2 | 0@1');
      check(steps[5]).equals(r'x^{} | 0@0');
      check(steps.last.startsWith('x2'), because: steps.join(' -> ')).isFalse;
    });

    test('1/2 Right Backspace Backspace keeps the fraction', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = emptyEditor();
      for (final key in <Key>[
        Key.one,
        Key.fraction,
        Key.two,
        Key.right,
        Key.backspace,
        Key.backspace,
      ]) {
        state = press(state, key, ids);
      }
      check(state.document.toLatex()).equals(r'\frac{1}{}');
      check(state.selection.extent.slotPath.single.slotIndex).equals(1);
    });
  });

  group('rules 2-3: start of a slot', () {
    test('1/2 Right then repeated Backspace removes 2, then the wrapper, '
        'then 1, one visible step at a time', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = emptyEditor();
      final steps = <String>[];
      final keys = <Key>[
        Key.one,
        Key.fraction,
        Key.two,
        Key.right,
        Key.backspace,
        Key.backspace,
        Key.backspace,
        Key.right,
        Key.backspace,
      ];
      for (var i = 0; i < keys.length; i++) {
        state = press(state, keys[i], ids);
        // Record from `1/2` onwards: the three typing keys are the setup.
        if (i >= 2) steps.add(_state(state));
      }
      check(steps, because: steps.join(' -> ')).deepEquals(<String>[
        r'\frac{1}{2} | 1@1',
        r'\frac{1}{2} | @1',
        r'\frac{1}{2} | 1@1',
        r'\frac{1}{} | 1@0',
        // The empty last slot unwinds with the caret after the kept `1`.
        '1 | @1',
        '1 | @1',
        ' | @0',
      ]);
    });

    test('1/ Backspace gives 1', () {
      final state = _typed(const <Key>[Key.one, Key.fraction, Key.backspace]);
      check(state.document.toLatex()).equals('1');
      check(state.selection.isCollapsed).isTrue;
    });

    test('Backspace at the start of a non-empty denominator moves to the '
        'end of the numerator', () {
      final state = _typed(const <Key>[
        Key.one,
        Key.fraction,
        Key.two,
        Key.left,
        Key.backspace,
      ]);
      check(state.document.toLatex()).equals(r'\frac{1}{2}');
      check(state.selection.isCollapsed).isTrue;
      check(state.selection.extent.slotPath.single.slotIndex).equals(0);
      check(state.selection.extent.offset).equals(1);
    });

    test('an entirely empty structure disappears in one press', () {
      final state = decodedAtEnd(r'x^{}');
      final script = state.document.root.children.last;
      final next = press(
        at(
          state,
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(script.id, 0)],
            offset: 0,
          ),
        ),
        Key.backspace,
        SequentialIdGenerator(start: 1),
      );
      check(next.document.toLatex()).equals('x');
    });
  });

  group('Delete mirrors Backspace', () {
    test('Delete before a fraction enters its first slot', () {
      final state = decodedAtEnd(r'\frac{1}{2}');
      final next = press(
        at(state, MathPosition(offset: 0)),
        Key.delete,
        SequentialIdGenerator(start: 1),
      );
      check(next.document.toLatex()).equals(r'\frac{1}{2}');
      check(next.selection.extent.slotPath.single.slotIndex).equals(0);
      check(next.selection.extent.offset).equals(0);
    });

    test('Delete at the end of a numerator moves to the denominator', () {
      final state = decodedAtEnd(r'\frac{1}{2}');
      final fraction = state.document.root.children.single;
      final next = press(
        at(
          state,
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
            offset: 1,
          ),
        ),
        Key.delete,
        SequentialIdGenerator(start: 1),
      );
      check(next.document.toLatex()).equals(r'\frac{1}{2}');
      check(next.selection.extent.slotPath.single.slotIndex).equals(1);
      check(next.selection.extent.offset).equals(0);
    });

    test('Delete at the end of the last slot unwraps an otherwise empty '
        'structure', () {
      final state = decodedAtEnd(r'\frac{}{}');
      final fraction = state.document.root.children.single;
      final next = press(
        at(
          state,
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
            offset: 0,
          ),
        ),
        Key.delete,
        SequentialIdGenerator(start: 1),
      );
      check(next.document.toLatex()).equals('');
    });

    test('Delete at the end of a populated last slot steps out', () {
      final state = decodedAtEnd(r'\frac{1}{2}');
      final next = press(state, Key.delete, SequentialIdGenerator(start: 1));
      check(next.document.toLatex()).equals(r'\frac{1}{2}');
      check(next.selection.extent.slotPath).isEmpty;
      check(next.selection.extent.offset).equals(1);
    });

    test('Delete x^2 from before the script enters it, then deletes 2', () {
      final ids = SequentialIdGenerator(start: 1000);
      var state = _typed(const <Key>[Key.x, Key.power, Key.two]);
      state = press(at(state, MathPosition(offset: 1)), Key.delete, ids);
      check(_state(state)).equals(r'x^2 | 0@0');
      state = press(state, Key.delete, ids);
      check(_state(state)).equals(r'x^{} | 0@0');
    });
  });

  group('randomized validity (probe group C)', () {
    const alphabet = <Key>[
      Key.one,
      Key.x,
      Key.plus,
      Key.fraction,
      Key.power,
      Key.subscript,
      Key.openParen,
      Key.left,
      Key.right,
      Key.backspace,
      Key.delete,
    ];
    for (var seed = 0; seed < 300; seed++) {
      test('seed $seed: Backspace/Delete keep carets valid', () {
        final random = Random(seed);
        final keys = List<Key>.generate(
          60,
          (_) => alphabet[random.nextInt(alphabet.length)],
        );
        final state = runKeys(
          emptyEditor(),
          keys,
          SequentialIdGenerator(start: 1),
        );
        check(
          resolveCaret(state.document, state.selection.base),
          because: keys.map((k) => k.label).join(' '),
        ).isNotNull;
        check(
          resolveCaret(state.document, state.selection.extent),
          because: keys.map((k) => k.label).join(' '),
        ).isNotNull;
      });
    }
  });
}
