import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:test/test.dart';

/// A wide, nested document: [count] sibling fractions, each with a symbol in
/// its numerator and a symbol (except the last) in its denominator. The last
/// fraction's denominator is the single empty slot (placeholder).
MathDocument _wideDocument(int count) {
  final children = <MathNode>[];
  for (var i = 0; i < count; i++) {
    children.add(
      FractionNode(
        id: 'f$i',
        numerator: MathSlot(<MathNode>[
          SymbolNode(id: 'n$i', value: 'a', kind: SymbolKind.variable),
        ]),
        denominator: i == count - 1
            ? MathSlot.empty
            : MathSlot(<MathNode>[
                SymbolNode(id: 'd$i', value: 'b', kind: SymbolKind.variable),
              ]),
      ),
    );
  }
  return MathDocument(root: MathSlot(children));
}

int _atomCount(MathDocument document) {
  var count = 0;
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      count++;
      for (final childSlot in node.slots) {
        visit(childSlot);
      }
    }
  }

  visit(document.root);
  return count;
}

/// Best elapsed microseconds of [repeats] runs (after a warm-up pass).
int _bestMicros(void Function() operation, {int repeats = 5}) {
  operation(); // warm up
  var best = 1 << 60;
  for (var i = 0; i < repeats; i++) {
    final sw = Stopwatch()..start();
    operation();
    sw.stop();
    if (sw.elapsedMicroseconds < best) best = sw.elapsedMicroseconds;
  }
  return best;
}

MathPosition _start() => MathPosition(offset: 0);

EditorState _state(MathDocument document) => EditorState(
  document: document,
  selection: MathSelection.collapsed(_start()),
);

void main() {
  // Generous limits: they catch a change in complexity, not a slow machine.
  const jumpBudgetMicros = 15_000;
  const scriptBudgetMicros = 6_000;

  test('jumpToNextPlaceholder stays fast on a wide nested document', () {
    final document = _wideDocument(4000);
    check(_atomCount(document)).isGreaterThan(8000);
    final micros = _bestMicros(
      () => EditorActions.jumpToNextPlaceholder(_state(document)),
    );
    check(
      micros,
      because:
          'jumpToNextPlaceholder over ${_atomCount(document)} atoms '
          'took ${micros}us',
    ).isLessThan(jumpBudgetMicros);
  });

  test('applyScript stays fast on a wide nested document', () {
    final document = _wideDocument(4000);
    check(_atomCount(document)).isGreaterThan(8000);
    final micros = _bestMicros(
      () => SmartInput.applyScript(_state(document), superscript: true),
    );
    check(
      micros,
      because:
          'applyScript over ${_atomCount(document)} atoms '
          'took ${micros}us',
    ).isLessThan(scriptBudgetMicros);
  });

  test('a stale MathPosition is a no-op for moveRight', () {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        SymbolNode(id: 'a', value: 'x', kind: SymbolKind.variable),
      ]),
    );
    final stale = MathPosition(
      slotPath: <SlotSegment>[SlotSegment('deleted', 0)],
      offset: 0,
    );
    // On the broken code this throws ArgumentError from childIndexInSlot.
    check(moveRight(document, stale)).equals(stale);
  });

  test('a stale MathPosition is a no-op for moveLeft', () {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        SymbolNode(id: 'a', value: 'x', kind: SymbolKind.variable),
      ]),
    );
    final stale = MathPosition(
      slotPath: <SlotSegment>[SlotSegment('deleted', 0)],
      offset: 0,
    );
    check(moveLeft(document, stale)).equals(stale);
  });

  test('a stale MathPosition is a no-op for jumpToNextPlaceholder', () {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        SymbolNode(id: 'a', value: 'x', kind: SymbolKind.variable),
      ]),
    );
    final stale = MathPosition(
      slotPath: <SlotSegment>[SlotSegment('deleted', 0)],
      offset: 0,
    );
    final state = EditorState(
      document: document,
      selection: MathSelection.collapsed(stale),
    );
    // On the broken code this throws ArgumentError from childIndexInSlot.
    check(EditorActions.jumpToNextPlaceholder(state)).equals(state);
  });

  test('a stale MathPosition is a no-op for applyScript', () {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        SymbolNode(id: 'a', value: 'x', kind: SymbolKind.variable),
      ]),
    );
    final stale = MathPosition(
      slotPath: <SlotSegment>[SlotSegment('deleted', 0)],
      offset: 0,
    );
    final state = EditorState(
      document: document,
      selection: MathSelection.collapsed(stale),
    );
    check(SmartInput.applyScript(state, superscript: true)).equals(state);
  });

  test('a stale selection end does not throw on moveRight', () {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        SymbolNode(id: 'a', value: 'x', kind: SymbolKind.variable),
      ]),
    );
    final selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(
        slotPath: <SlotSegment>[SlotSegment('deleted', 0)],
        offset: 0,
      ),
    );
    final after = moveRightSelection(document, selection);
    check(after.base).equals(selection.base);
    check(after.extent).equals(selection.extent);
  });
}
