/// Small-backlog items: duplicate matrix row/column,
/// Ctrl-boundary deletion/home/end, max construct depth, function
/// auto-parenthesization, script-operand requirement.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show
        CaretNavigation,
        documentDepth,
        EditorActions,
        MatrixEditing,
        slotDepth,
        SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

Set<String> _allIds(MathNode node) {
  final ids = <String>{node.id};
  for (final slot in node.slots) {
    for (final child in slot.children) {
      ids.addAll(_allIds(child));
    }
  }
  return ids;
}

SymbolNode _sym(String id, String value) =>
    SymbolNode(id: id, value: value, kind: SymbolKind.variable);

MathSlot _cell(String id, String value) => MathSlot([_sym(id, value)]);

void main() {
  group('MathNode.withId', () {
    test('remints the node id and preserves fields and slots', () {
      final fraction = FractionNode(
        id: 'f',
        numerator: MathSlot([_sym('a', 'a')]),
        denominator: MathSlot([_sym('b', 'b')]),
      );
      final copy = fraction.withId('f2') as FractionNode;
      check(copy.id).equals('f2');
      check(copy.numerator).equals(fraction.numerator);
      check(copy.denominator).equals(fraction.denominator);
      check(copy.equalsIgnoringIds(fraction)).isTrue;
      check(copy == fraction).isFalse;
    });

    test('leaf nodes remint cleanly', () {
      final symbol = _sym('x', 'x');
      check((symbol.withId('y') as SymbolNode).value).equals('x');
      final raw = RawLatexNode(id: 'r', latex: r'\foo');
      check((raw.withId('r2') as RawLatexNode).latex).equals(r'\foo');
    });
  });

  group('duplicate matrix row/column', () {
    MatrixNode grid() => MatrixNode(
      id: 'm',
      environment: 'pmatrix',
      rows: [
        [_cell('a', 'a'), _cell('b', 'b')],
        [_cell('c', 'c'), _cell('d', 'd')],
      ],
    );

    EditorState stateIn(MatrixNode matrix, int slotIndex) => EditorState(
      document: MathDocument(root: MathSlot([matrix])),
      selection: MathSelection.collapsed(
        MathPosition(slotPath: [SlotSegment('m', slotIndex)], offset: 0),
      ),
    );

    test('duplicateRow copies below with fresh ids and moves caret', () {
      final state = stateIn(grid(), 0);
      final next = MatrixEditing.duplicateRow(
        state,
        ids: SequentialIdGenerator(),
      );
      final matrix = next.document.root.children.single as MatrixNode;
      check(matrix.rows.length).equals(3);
      check(
        matrix.rows[1]
            .map((s) => (s.children.single as SymbolNode).value)
            .toList(),
      ).deepEquals(['a', 'b']);
      check(
        matrix.rows[1][0].children.single.equalsIgnoringIds(
          matrix.rows[0][0].children.single,
        ),
      ).isTrue;
      final originalIds = _allIds(matrix.rows[0][0].children.single);
      final copyIds = _allIds(matrix.rows[1][0].children.single);
      check(copyIds.intersection(originalIds)).isEmpty;
      // Caret in first cell of the copy (row 1, col 0 → slotIndex 2).
      check(next.selection.extent.slotPath).deepEquals([SlotSegment('m', 2)]);
    });

    test('duplicateColumn copies right with fresh ids', () {
      final state = stateIn(grid(), 1);
      final next = MatrixEditing.duplicateColumn(
        state,
        ids: SequentialIdGenerator(),
      );
      final matrix = next.document.root.children.single as MatrixNode;
      check(matrix.rows.every((row) => row.length == 3)).isTrue;
      check(
        (matrix.rows[0][2].children.single as SymbolNode).value,
      ).equals('b');
      final copyIds = _allIds(matrix.rows[0][2].children.single);
      final originalIds = _allIds(matrix.rows[0][1].children.single);
      check(copyIds.intersection(originalIds)).isEmpty;
      // Caret in the copy (row 0, col 2 → slotIndex 2).
      check(next.selection.extent.slotPath).deepEquals([SlotSegment('m', 2)]);
    });

    test('duplicateColumn pads ragged rows with an empty cell', () {
      final ragged = MatrixNode(
        id: 'm',
        environment: 'pmatrix',
        rows: [
          [_cell('a', 'a'), _cell('b', 'b')],
          [_cell('c', 'c')],
        ],
      );
      final next = MatrixEditing.duplicateColumn(
        stateIn(ragged, 1),
        ids: SequentialIdGenerator(),
      );
      final matrix = next.document.root.children.single as MatrixNode;
      check(matrix.rows[0].length).equals(3);
      check(matrix.rows[1].length).equals(2);
      check(matrix.rows[1][1].isEmpty).isTrue;
    });

    test('outside a matrix both ops are no-ops', () {
      final state = EditorState(
        document: MathDocument(root: MathSlot([_sym('a', 'a')])),
        selection: MathSelection.collapsed(MathPosition(offset: 1)),
      );
      check(identical(MatrixEditing.duplicateRow(state), state)).isTrue;
      check(identical(MatrixEditing.duplicateColumn(state), state)).isTrue;
    });
  });

  group('Ctrl+Backspace/Delete and Ctrl+Home/End', () {
    EditorState stateAt(MathDocument doc, MathPosition caret) =>
        EditorState(document: doc, selection: MathSelection.collapsed(caret));

    test('deleteToSlotStart deletes only the caret slot prefix', () {
      final doc = LatexCodec.decode(r'a+\frac{bc}{d}');
      final fraction = doc.root.children[2];
      final state = stateAt(
        doc,
        MathPosition(slotPath: [SlotSegment(fraction.id, 0)], offset: 2),
      );
      final next = EditorActions.deleteToSlotStart(state);
      check(next.document.toLatex()).equals(r'a+\frac{}{d}');
      check(next.selection.extent.offset).equals(0);
    });

    test('deleteToSlotEnd deletes only the caret slot suffix', () {
      final doc = LatexCodec.decode(r'a+\frac{bc}{d}');
      final fraction = doc.root.children[2];
      final state = stateAt(
        doc,
        MathPosition(slotPath: [SlotSegment(fraction.id, 0)], offset: 1),
      );
      final next = EditorActions.deleteToSlotEnd(state);
      check(next.document.toLatex()).equals(r'a+\frac{b}{d}');
      check(next.selection.extent.offset).equals(1);
    });

    test('slot-boundary deletes are no-ops at the boundary', () {
      final doc = LatexCodec.decode('ab');
      final atStart = stateAt(doc, MathPosition(offset: 0));
      check(EditorActions.deleteToSlotStart(atStart)).equals(atStart);
      final atEnd = stateAt(doc, MathPosition(offset: 2));
      check(EditorActions.deleteToSlotEnd(atEnd)).equals(atEnd);
    });

    test('document home/end jump across nesting in one move', () {
      final doc = LatexCodec.decode(r'a+\frac{b}{c}');
      final fraction = doc.root.children[2];
      final inside = MathPosition(
        slotPath: [SlotSegment(fraction.id, 0)],
        offset: 1,
      );
      final state = stateAt(doc, inside);

      final home = CaretNavigation.moveToDocumentStart(state);
      check(home.selection.extent).equals(MathPosition(offset: 0));

      final end = CaretNavigation.moveToDocumentEnd(home);
      // Linear order ends after the fraction at the root.
      check(end.selection.extent).equals(MathPosition(offset: 3));
      check(fraction.id).isNotNull;
    });

    test('depth measures slot nesting', () {
      check(documentDepth(LatexCodec.decode(''))).equals(1);
      check(documentDepth(LatexCodec.decode('ab'))).equals(1);
      check(documentDepth(LatexCodec.decode(r'\frac{a}{b}'))).equals(2);
      check(
        documentDepth(LatexCodec.decode(r'\frac{\frac{a}{b}}{c}')),
      ).equals(3);
      check(slotDepth(MathSlot.empty)).equals(1);
    });

    test('document-end extend keeps the base', () {
      final doc = LatexCodec.decode('ab');
      final state = stateAt(doc, MathPosition(offset: 1));
      final next = CaretNavigation.moveToDocumentEnd(state, extend: true);
      check(next.selection.base).equals(MathPosition(offset: 1));
      check(next.selection.extent).equals(MathPosition(offset: 2));
      check(next.selection.isCollapsed).isFalse;
    });
  });

  group('auto-parenthesized functions and script operand', () {
    test('materialize opens an empty argument group when opted in', () {
      final state = EditorState(
        document: LatexCodec.decode('sin'),
        selection: MathSelection.collapsed(MathPosition(offset: 3)),
      );
      final next = SmartInput.materializeTypedName(
        state,
        autoParenthesizeFunctions: true,
      );
      check(next.document.toLatex()).equals(r'\sin\left(\right)');
      // Caret inside the delimiter body.
      check(next.selection.extent.slotPath.length).equals(1);
      check(next.selection.extent.offset).equals(0);
    });

    test('materialize keeps the bare function by default', () {
      final state = EditorState(
        document: LatexCodec.decode('sin'),
        selection: MathSelection.collapsed(MathPosition(offset: 3)),
      );
      final next = SmartInput.materializeTypedName(state);
      check(next.document.toLatex()).equals(r'\sin');
      check(next.selection.extent).equals(MathPosition(offset: 1));
    });

    test('supSubsRequireOperand refuses operand-less scripts', () {
      const policy = MathConstructPolicy(supSubsRequireOperand: true);
      final empty = EditorState(
        document: MathDocument(),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      check(
        identical(SmartInput.applyCharacter(empty, '^', policy: policy), empty),
      ).isTrue;

      final afterOperator = EditorState(
        document: LatexCodec.decode('a+'),
        selection: MathSelection.collapsed(MathPosition(offset: 2)),
      );
      check(
        identical(
          SmartInput.applyCharacter(afterOperator, '_', policy: policy),
          afterOperator,
        ),
      ).isTrue;
    });

    test('supSubsRequireOperand still scripts after a real operand', () {
      const policy = MathConstructPolicy(supSubsRequireOperand: true);
      final state = EditorState(
        document: LatexCodec.decode('a'),
        selection: MathSelection.collapsed(MathPosition(offset: 1)),
      );
      final next = SmartInput.applyCharacter(state, '^', policy: policy);
      check(identical(next, state)).isFalse;
      check(next.selection.extent.slotPath.isNotEmpty).isTrue;
    });

    test('operand requirement is off by default', () {
      final empty = EditorState(
        document: MathDocument(),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      final next = SmartInput.applyCharacter(empty, '^');
      check(identical(next, empty)).isFalse;
    });

    test('calculator preset enables both switches, default does not', () {
      check(MathConstructPolicy.all.autoParenthesizeFunctions).isFalse;
      check(MathConstructPolicy.all.supSubsRequireOperand).isFalse;
      check(MathConstructPolicy.calculator.autoParenthesizeFunctions).isTrue;
      check(MathConstructPolicy.calculator.supSubsRequireOperand).isTrue;
    });

    test('copyWith can clear the calculator depth limit', () {
      final cleared = MathConstructPolicy.calculator.copyWith(
        maxConstructDepth: null,
      );
      check(cleared.maxConstructDepth == null).isTrue;
      // Omitting the argument keeps the preset limit.
      check(
        MathConstructPolicy.calculator.copyWith().maxConstructDepth,
      ).equals(64);
    });
  });
}
