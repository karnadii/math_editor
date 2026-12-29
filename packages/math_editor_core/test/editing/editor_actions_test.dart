import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show EditorActions;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathNode _sym(
  String id,
  String value, [
  SymbolKind kind = SymbolKind.variable,
]) => SymbolNode(id: id, value: value, kind: kind);

MathDocument _doc(List<MathNode> children) =>
    MathDocument(root: MathSlot(children));

EditorState _state(MathDocument document, {int offset = 0}) => EditorState(
  document: document,
  selection: MathSelection.collapsed(MathPosition(offset: offset)),
);

void main() {
  group('EditorActions.insertNode / insertSymbol', () {
    test('inserts into an empty document and places the caret after', () {
      final state = _state(const MathDocument());
      final node = _sym('n1', 'x');
      final next = EditorActions.insertNode(state, node);

      check(next.document.root.length).equals(1);
      check(next.document.root.children.single.equalsIgnoringIds(node)).isTrue;
      check(next.selection.extent).equals(MathPosition(offset: 1));
      check(state.document.root.isEmpty).isTrue; // input unchanged
    });

    test('uses an injected id generator for inserted symbols', () {
      final state = _state(const MathDocument());
      final next = EditorActions.insertSymbol(
        state,
        '2',
        ids: SequentialIdGenerator(start: 7),
      );
      final inserted = next.document.root.children.single as SymbolNode;

      check(inserted.id).equals('n7');
      check(inserted.kind).equals(SymbolKind.number);
    });

    test('replaces a same-slot selection with the inserted node', () {
      final state = EditorState(
        document: _doc([
          _sym('a', 'x'),
          _sym('b', '+', SymbolKind.operator),
          _sym('c', '1', SymbolKind.number),
        ]),
        selection: MathSelection(
          base: MathPosition(offset: 1),
          extent: MathPosition(offset: 2),
        ),
      );
      final next = EditorActions.insertNode(state, _sym('d', 'y'));
      final expected = _doc([
        _sym('x', 'x'),
        _sym('y', 'y'),
        _sym('z', '1', SymbolKind.number),
      ]);

      check(next.document.equalsIgnoringIds(expected)).isTrue;
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });

    test('inserts a decoded sequence in one action', () {
      final state = _state(const MathDocument());
      final next = EditorActions.insertNodes(state, [
        _sym('a', 'x'),
        _sym('b', '+', SymbolKind.operator),
      ]);
      check(next.document.root.length).equals(2);
      check(next.selection.extent).equals(MathPosition(offset: 2));
    });
  });

  group('EditorActions movement', () {
    test('moveLeft and moveRight wrap the selection traversal API', () {
      final state = _state(_doc([_sym('a', 'x'), _sym('b', '1')]), offset: 2);
      check(
        EditorActions.moveLeft(state).selection.extent,
      ).equals(MathPosition(offset: 1));
      check(
        EditorActions.moveRight(state).selection.extent,
      ).equals(MathPosition(offset: 2));
    });

    test('extend keeps the base fixed', () {
      final state = _state(_doc([_sym('a', 'x'), _sym('b', '1')]), offset: 1);
      final moved = EditorActions.moveRight(state, extend: true).selection;
      check(moved.isCollapsed).isFalse;
      check(moved.base).equals(MathPosition(offset: 1));
      check(moved.extent).equals(MathPosition(offset: 2));
    });
  });

  group('EditorActions.wrapInFraction', () {
    test('wraps the selection and moves the caret into the denominator', () {
      final state = EditorState(
        document: _doc([_sym('a', 'x'), _sym('b', 'y')]),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 2),
        ),
      );
      final next = EditorActions.wrapInFraction(
        state,
        ids: SequentialIdGenerator(start: 10),
      );
      final fraction = next.document.root.children.single as FractionNode;

      check(fraction.id).equals('n10');
      check(
        fraction.numerator.equalsIgnoringIds(
          MathSlot([_sym('ignored', 'x'), _sym('also', 'y')]),
        ),
      ).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
      check(next.selection.extent).equals(
        MathPosition(slotPath: const [SlotSegment('n10', 1)], offset: 0),
      );
    });

    test('inserts an empty fraction on a collapsed caret', () {
      final state = _state(_doc([_sym('a', 'x')]), offset: 1);
      final next = EditorActions.wrapInFraction(
        state,
        ids: SequentialIdGenerator(start: 3),
      );
      final fraction = next.document.root.children[1] as FractionNode;

      check(fraction.numerator.isEmpty).isTrue;
      check(fraction.denominator.isEmpty).isTrue;
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: const [SlotSegment('n3', 1)], offset: 0));
    });
  });

  group('EditorActions deletion', () {
    test('deleteBackward removes the node before the caret', () {
      final state = _state(
        _doc([_sym('a', 'x'), _sym('b', '1', SymbolKind.number)]),
        offset: 2,
      );
      final next = EditorActions.deleteBackward(state);
      check(next.document.root.length).equals(1);
      check(
        next.document.root.children.single.equalsIgnoringIds(_sym('a', 'x')),
      ).isTrue;
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('deleteForward removes the node after the caret', () {
      final state = _state(
        _doc([_sym('a', 'x'), _sym('b', '1', SymbolKind.number)]),
        offset: 0,
      );
      final next = EditorActions.deleteForward(state);
      check(next.document.root.length).equals(1);
      check(
        next.document.root.children.single.equalsIgnoringIds(
          _sym('b', '1', SymbolKind.number),
        ),
      ).isTrue;
      check(next.selection.extent).equals(MathPosition(offset: 0));
    });

    test('both deletions remove a whole selection', () {
      final state = EditorState(
        document: _doc([_sym('a', 'x'), _sym('b', 'y')]),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 2),
        ),
      );
      check(EditorActions.deleteBackward(state).document.root.isEmpty).isTrue;
      check(EditorActions.deleteForward(state).document.root.isEmpty).isTrue;
    });

    test('deletion at a slot boundary is a no-op', () {
      final atStart = _state(_doc([_sym('a', 'x')]));
      final atEnd = _state(_doc([_sym('a', 'x')]), offset: 1);
      check(EditorActions.deleteBackward(atStart)).equals(atStart);
      check(EditorActions.deleteForward(atEnd)).equals(atEnd);
    });
  });

  group('EditorActions.jumpToNextPlaceholder', () {
    test('moves to the next empty slot in document order', () {
      final fraction = FractionNode(
        id: 'f',
        numerator: MathSlot([_sym('a', 'a')]),
        denominator: MathSlot.empty,
      );
      final document = _doc([fraction, _sym('b', 'b')]);
      final next = EditorActions.jumpToNextPlaceholder(_state(document));
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: [SlotSegment('f', 1)], offset: 0));
    });

    test('stays put when there is no later placeholder', () {
      final state = _state(_doc([_sym('a', 'x')]));
      check(EditorActions.jumpToNextPlaceholder(state)).equals(state);
    });
  });

  test('selectedNodes returns the covered whole nodes', () {
    final state = EditorState(
      document: _doc([_sym('a', 'x'), _sym('b', 'y')]),
      selection: MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      ),
    );
    final selected = EditorActions.selectedNodes(state);
    check(selected.length).equals(2);
    check(selected.first.equalsIgnoringIds(_sym('a', 'x'))).isTrue;
    check(
      EditorActions.selectedNodes(_state(_doc([_sym('a', 'x')]))).isEmpty,
    ).isTrue;
  });
}
