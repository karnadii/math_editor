import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show EditorActions;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/caret_order.dart'
    show allCaretPositions, resolveCaret;
import 'package:math_editor_core/src/selection/traversal.dart'
    show moveLeft, moveRight;
import 'package:test/test.dart';

import 'random_session.dart';

/// Token for a leaf atom, ignoring document-unique ids.
String _atomToken(MathNode node) => switch (node) {
  SymbolNode() => 'symbol:${node.value}:${node.kind.name}',
  FunctionNode() => 'function:${node.name}',
  RawLatexNode() => 'raw:${node.latex}',
  CommandBufferNode() => 'buffer:${node.buffer}',
  _ => '${node.runtimeType}',
};

/// Multiset of non-empty content atoms at every depth of [document].
///
/// A structure is not an atom: unwrapping one removes a wrapper, not content.
Map<String, int> _atoms(MathSlot slot, [Map<String, int>? into]) {
  final result = into ?? <String, int>{};
  for (final child in slot.children) {
    if (child.slots.isEmpty) {
      final token = _atomToken(child);
      if (token.isNotEmpty) result[token] = (result[token] ?? 0) + 1;
    }
    for (final nested in child.slots) {
      _atoms(nested, result);
    }
  }
  return result;
}

Map<String, int> _atomsOf(MathDocument document) => _atoms(document.root);

/// Content atoms held in slot 0 of scripts and big operators.
///
/// A script's slot 0 is its exponent and a big operator's is its lower limit.
/// Flattening either structure moves these atoms into the parent without
/// deleting them, which is the defect; a real content deletion removes
/// them from the multiset instead.
int _atomsInLeadingScriptSlots(MathSlot slot, [Set<String>? into]) {
  final ids = into ?? <String>{};

  void collectAtoms(MathSlot source) {
    for (final child in source.children) {
      if (child.slots.isEmpty) ids.add(child.id);
      for (final nested in child.slots) {
        collectAtoms(nested);
      }
    }
  }

  for (final child in slot.children) {
    if ((child is ScriptNode || child is BigOpNode) &&
        child.slots.isNotEmpty &&
        !child.slots.first.isEmpty) {
      collectAtoms(child.slots.first);
    }
    for (final nested in child.slots) {
      _atomsInLeadingScriptSlots(nested, ids);
    }
  }
  return ids.length;
}

/// Removes [other]'s counts from [source], returning the positive remainder.
Map<String, int> _difference(Map<String, int> source, Map<String, int> other) {
  final result = <String, int>{};
  for (final entry in source.entries) {
    final left = entry.value - (other[entry.key] ?? 0);
    if (left > 0) result[entry.key] = left;
  }
  return result;
}

int _countNodes(
  MathSlot slot,
  bool Function(MathNode node) predicate, [
  int count = 0,
]) {
  for (final child in slot.children) {
    if (predicate(child)) count++;
    for (final nested in child.slots) {
      count = _countNodes(nested, predicate, count);
    }
  }
  return count;
}

/// A structure whose content a flattening edit would put at risk.
///
/// For scripts and big operators slot 0 is the exponent / lower limit, so
/// content there counts as loaded too. Other structures may still unwrap
/// slot 0, so only their later slots count.
bool _isLoadedStructure(MathNode node) => switch (node) {
  ScriptNode() || BigOpNode() => node.slots.any((slot) => !slot.isEmpty),
  _ => node.slots.length > 1 && node.slots.skip(1).any((slot) => !slot.isEmpty),
};

void main() {
  group('caret invariants over seeded sessions', () {
    for (final session in sessions()) {
      final label = session.describe;

      test('$label: Right/Left are mutual inverses', () {
        final (state, _) = session.play();
        final document = state.document;
        final order = allCaretPositions(document);
        for (var i = 0; i < order.length; i++) {
          final caret = order[i];
          // Right is a no-op at the last caret, so only the interior carets
          // can be recovered by pressing Left after Right.
          if (i < order.length - 1) {
            check(
              moveLeft(document, moveRight(document, caret)),
              because: label,
            ).equals(caret);
          }
          // Left is a no-op at the first caret, so only the interior carets
          // can be recovered by pressing Right after Left.
          if (i > 0) {
            check(
              moveRight(document, moveLeft(document, caret)),
              because: label,
            ).equals(caret);
          }
        }
        check(
          moveRight(document, order.last),
          because: label,
        ).equals(order.last);
        check(
          moveLeft(document, order.first),
          because: label,
        ).equals(order.first);
      });

      test('$label: Right walk equals allCaretPositions', () {
        final (state, _) = session.play();
        final document = state.document;
        final order = allCaretPositions(document);
        var caret = order.first;
        final walked = <MathPosition>[caret];
        while (true) {
          final next = moveRight(document, caret);
          if (next == caret) break;
          walked.add(next);
          caret = next;
        }
        check(walked, because: label).deepEquals(order);
        check(walked.toSet().length, because: label).equals(walked.length);
      });

      test('$label: base and extent stay valid after every key', () {
        final (_, afterEach) = session.play();
        for (final state in afterEach) {
          check(
            resolveCaret(state.document, state.selection.base),
            because: label,
          ).isNotNull;
          check(
            resolveCaret(state.document, state.selection.extent),
            because: label,
          ).isNotNull;
        }
      });

      test('I11b $label: one press removes at most one atom or one empty '
          'structure', () {
        final ids = SequentialIdGenerator(start: 1);
        var state = emptyEditor();
        for (var i = 0; i < session.keys.length; i++) {
          final key = session.keys[i];
          final before = state;
          state = press(state, key, ids);
          if (key != Key.backspace && key != Key.delete) continue;
          // Rule 4 allows deleting a whole user selection; these sessions
          // never build one, so only the collapsed-caret rules apply.
          final because =
              '${session.describe} key #$i ${key.label}; '
              'before=${before.document.toLatex()} '
              'after=${state.document.toLatex()}';
          check(before.selection.isCollapsed, because: because).isTrue;

          final removedAtoms = _difference(
            _atomsOf(before.document),
            _atomsOf(state.document),
          );
          final addedAtoms = _difference(
            _atomsOf(state.document),
            _atomsOf(before.document),
          );
          final structureDelta =
              _countNodes(
                before.document.root,
                (node) => node.slots.isNotEmpty,
              ) -
              _countNodes(state.document.root, (node) => node.slots.isNotEmpty);
          final loadedBefore = _countNodes(
            before.document.root,
            _isLoadedStructure,
          );
          final loadedAfter = _countNodes(
            state.document.root,
            _isLoadedStructure,
          );

          // A deletion never invents content.
          check(addedAtoms.isEmpty, because: because).isTrue;
          // A structure may be removed (an unwrap), never created, and at
          // most one thing changes per press.
          check(
            structureDelta >= 0 && structureDelta <= 1,
            because: because,
          ).isTrue;
          check(
            removedAtoms.length + structureDelta <= 1,
            because: '$because removed=$removedAtoms delta=$structureDelta',
          ).isTrue;
          // Unwrapping is legal only when nothing outside the first slot
          // holds content; a loaded structure may stop being loaded only by
          // deleting the atom that loaded it, never by flattening it. A
          // script/big operator keeps its slot 0 content, so losing "loaded"
          // status without removing an atom is the defect.
          check(
            loadedBefore - loadedAfter <= removedAtoms.length + structureDelta,
            because:
                '$because loaded $loadedBefore -> $loadedAfter, '
                'removed=$removedAtoms delta=$structureDelta',
          ).isTrue;
          final leadingBefore = _atomsInLeadingScriptSlots(
            before.document.root,
          );
          final leadingAfter = _atomsInLeadingScriptSlots(state.document.root);
          check(
            leadingBefore - leadingAfter <= removedAtoms.length,
            because:
                '$because leading $leadingBefore -> $leadingAfter, '
                'removed=$removedAtoms delta=$structureDelta',
          ).isTrue;
        }
      });
    }

    group('regression locks', () {
      /// Both endpoints stay raw, so changing direction restores the anchor.
      test('Shift+Right then Shift+Left is the identity', () {
        final state = decodedAtEnd(r'a+\frac{b}{c}+x^{2}+\sqrt{y}');
        final order = allCaretPositions(state.document);
        final failures = <MathPosition>[];
        for (final caret in order) {
          final start = at(state, caret);
          final grown = EditorActions.moveRight(start, extend: true);
          if (grown.selection.isCollapsed) continue;
          final back = EditorActions.moveLeft(grown, extend: true);
          if (back.selection != start.selection) failures.add(caret);
        }
        check(
          failures.length,
          because: '${failures.length} of ${order.length} carets',
        ).equals(0);
      });

      /// Backspace after `x^2` must not turn it into `x2`.
      test('Backspace never flattens a non-empty slot', () {
        final state = runKeys(emptyEditor(), const <Key>[
          Key.x,
          Key.power,
          Key.two,
          Key.right,
          Key.backspace,
          Key.backspace,
        ], SequentialIdGenerator(start: 1));
        final latex = state.document.toLatex();
        check(latex == 'x2', because: 'flattened to $latex').isFalse;
        check(latex).equals(r'x^{}');
      });
    });
  });
}
