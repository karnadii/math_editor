import 'dart:io';
import 'dart:math';

import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/caret_order.dart'
    show resolveCaret;
import 'package:math_editor_core/src/selection/vertical_navigation.dart'
    show verticalCandidates;

/// Number of seeded sessions generated when [kSeedEnvironmentVariable] is unset.
const int kSessionCount = 300;

/// Number of keystrokes replayed in every session.
const int kKeysPerSession = 50;

/// Environment variable that pins the run to a single seed.
const String kSeedEnvironmentVariable = 'P15_SEED';

/// One keystroke understood by the replay harness.
///
/// The [label] is the literal character for typing keys and a short name for
/// navigation and editing keys. It is printed in failure messages so a seed
/// can be replayed without guessing the sequence.
enum Key {
  /// Digit `1`.
  one('1'),

  /// Digit `2`.
  two('2'),

  /// Digit `9`.
  nine('9'),

  /// Letter `x`.
  x('x'),

  /// Letter `y`.
  y('y'),

  /// Letter `a`.
  a('a'),

  /// Addition operator.
  plus('+'),

  /// Subtraction operator.
  minus('-'),

  /// Equality relation.
  equals('='),

  /// Fraction key, `/`.
  fraction('/'),

  /// Superscript key, `^`.
  power('^'),

  /// Subscript key, `_`.
  subscript('_'),

  /// Square-root template key.
  sqrt('sqrt'),

  /// Opening parenthesis.
  openParen('('),

  /// Closing parenthesis.
  closeParen(')'),

  /// Left arrow.
  left('Left'),

  /// Right arrow.
  right('Right'),

  /// Up arrow.
  up('Up'),

  /// Down arrow.
  down('Down'),

  /// Backspace key.
  backspace('Backspace'),

  /// Delete key.
  delete('Delete'),

  /// Tab key.
  tab('Tab');

  const Key(this.label);

  /// The symbol printed for this key in a failure report.
  final String label;
}

/// Keys sampled uniformly for every session.
const List<Key> kAlphabet = <Key>[
  Key.one,
  Key.two,
  Key.nine,
  Key.x,
  Key.y,
  Key.a,
  Key.plus,
  Key.minus,
  Key.equals,
  Key.fraction,
  Key.power,
  Key.subscript,
  Key.sqrt,
  Key.openParen,
  Key.closeParen,
  Key.left,
  Key.right,
  Key.up,
  Key.down,
  Key.backspace,
  Key.delete,
  Key.tab,
];

/// Applies one keystroke to [state] and returns the resulting state.
EditorState press(EditorState state, Key key, IdGenerator ids) => switch (key) {
  Key.left => EditorActions.moveLeft(state),
  Key.right => EditorActions.moveRight(state),
  Key.up => _moveVertical(state, up: true),
  Key.down => _moveVertical(state, up: false),
  Key.backspace => SmartInput.backspace(state),
  Key.delete => EditorActions.deleteForward(state),
  Key.tab => SmartInput.tab(state),
  Key.sqrt => _insertSquareRoot(state, ids),
  _ => typeCharacter(state, key.label, ids),
};

/// Types one character the way the Flutter controller does.
EditorState typeCharacter(
  EditorState state,
  String character,
  IdGenerator ids,
) {
  final smart = SmartInput.applyCharacter(state, character, ids: ids);
  if (smart != state) return smart;
  return EditorActions.insertSymbol(state, character, ids: ids);
}

/// Applies [keys] in order from [start].
EditorState runKeys(EditorState start, Iterable<Key> keys, IdGenerator ids) {
  var state = start;
  for (final key in keys) {
    state = press(state, key, ids);
  }
  return state;
}

/// A fresh, empty editor with a collapsed caret at the document start.
EditorState emptyEditor() => EditorState(
  document: const MathDocument(),
  selection: MathSelection.collapsed(MathPosition(offset: 0)),
);

/// Builds an editor whose document is [latex] and whose caret is at the end.
EditorState decodedAtEnd(String latex) {
  final document = LatexCodec.decode(
    latex,
    ids: SequentialIdGenerator(start: 1),
  );
  return EditorState(
    document: document,
    selection: MathSelection.collapsed(
      MathPosition(offset: document.root.length),
    ),
  );
}

/// Returns [state] with a collapsed caret at [position].
EditorState at(EditorState state, MathPosition position) => EditorState(
  document: state.document,
  selection: MathSelection.collapsed(position),
);

/// One reproducible seeded run of [kKeysPerSession] keystrokes.
final class RandomSession {
  /// Creates a session from its [seed] and exact [keys].
  const RandomSession(this.seed, this.keys);

  /// The seed passed to [Random] to generate [keys].
  final int seed;

  /// The keystrokes replayed by [play].
  final List<Key> keys;

  /// Seed and full key list, attached to every failing assertion.
  String get describe =>
      'seed=$seed keys=${keys.map((key) => key.label).toList()}';

  /// Replays the session, returning the final state and the state after each
  /// keystroke (used by the validity check).
  (EditorState, List<EditorState>) play() {
    final ids = SequentialIdGenerator(start: 1);
    var state = emptyEditor();
    final afterEach = <EditorState>[];
    for (final key in keys) {
      state = press(state, key, ids);
      afterEach.add(state);
    }
    return (state, afterEach);
  }
}

/// Seeds to run: the value of [kSeedEnvironmentVariable] when valid,
/// otherwise `0 .. kSessionCount - 1`.
List<int> sessionSeeds() {
  final override = Platform.environment[kSeedEnvironmentVariable];
  if (override != null) {
    final parsed = int.tryParse(override);
    if (parsed != null) return <int>[parsed];
  }
  return List<int>.generate(kSessionCount, (index) => index);
}

/// Builds the deterministic session for [seed].
RandomSession sessionFor(int seed) {
  final random = Random(seed);
  return RandomSession(
    seed,
    List<Key>.generate(
      kKeysPerSession,
      (_) => kAlphabet[random.nextInt(kAlphabet.length)],
    ),
  );
}

/// All sessions selected by the current seed override.
Iterable<RandomSession> sessions() => sessionSeeds().map(sessionFor);

/// Moves the caret to the first valid vertical candidate, or stays put.
///
/// Core supplies candidates only; a pure-Dart harness has no caret
/// geometry to pick the nearest one, so it deterministically takes the first
/// candidate that resolves against the current document.
EditorState _moveVertical(EditorState state, {required bool up}) {
  final candidates = verticalCandidates(
    state.document,
    state.selection.extent,
    up: up,
  );
  for (final candidate in candidates) {
    if (_isResolved(state, candidate)) {
      return at(state, candidate);
    }
  }
  return state;
}

/// Inserts a square root with an empty radicand and puts the caret inside it.
EditorState _insertSquareRoot(EditorState state, IdGenerator ids) {
  final node = RadicalNode(id: ids.next(), radicand: MathSlot.empty);
  final inserted = EditorActions.insertNode(state, node);
  return at(
    inserted,
    MathPosition(
      slotPath: <SlotSegment>[
        ...inserted.selection.extent.slotPath,
        SlotSegment(node.id, 0),
      ],
      offset: 0,
    ),
  );
}

/// Whether [position] still addresses a real slot in [state]'s document.
bool _isResolved(EditorState state, MathPosition position) =>
    resolveCaret(state.document, position) != null;
