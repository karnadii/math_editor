import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show
        appendToCommand,
        commitCommand,
        KatexLowering,
        MatrixEditing,
        SmartInput,
        startCommand;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/selection/slot_path.dart' show slotAtPath;
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:test/test.dart';

MathDocument _fractionDoc() => MathDocument(
  root: MathSlot([
    SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
    FractionNode(
      id: 'f',
      numerator: MathSlot([
        SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
      ]),
      denominator: MathSlot([
        SymbolNode(id: 'c', value: 'c', kind: SymbolKind.variable),
      ]),
    ),
    SymbolNode(id: 'z', value: 'z', kind: SymbolKind.variable),
  ]),
);

SymbolNode _symbol(String id, String value, SymbolKind kind) =>
    SymbolNode(id: id, value: value, kind: kind);

EditorState _stateAt(MathDocument document, MathPosition caret) =>
    EditorState(document: document, selection: MathSelection.collapsed(caret));

void main() {
  group('policy', () {
    test('every parity option defaults off and calculator enables all', () {
      const off = MathConstructPolicy.all;
      check(off.leftRightIntoTopSlot).isFalse;
      check(off.groupDigits).isFalse;
      check(off.spaceEscapesBlock).isFalse;
      check(off.prefillSumLowerLimit).isFalse;
      check(off.visualCasesComma).isFalse;
      check(off.autoGrowMatrix).isFalse;

      const calc = MathConstructPolicy.calculator;
      check(calc.leftRightIntoTopSlot).isTrue;
      check(calc.groupDigits).isTrue;
      check(calc.spaceEscapesBlock).isTrue;
      check(calc.prefillSumLowerLimit).isTrue;
      check(calc.visualCasesComma).isTrue;
      check(calc.autoGrowMatrix).isTrue;
    });

    test('copyWith, equality and hash cover the parity options', () {
      const base = MathConstructPolicy.all;
      final one = base.copyWith(groupDigits: true);
      check(one.groupDigits).isTrue;
      check(one.spaceEscapesBlock).isFalse;
      check(one == base.copyWith(groupDigits: true)).isTrue;
      check(one == base).isFalse;
      check(one.hashCode).equals(base.copyWith(groupDigits: true).hashCode);
      check(base.copyWith(autoGrowMatrix: true) == base).isFalse;
      check(base.copyWith(leftRightIntoTopSlot: true) == base).isFalse;
      check(base.copyWith(prefillSumLowerLimit: true) == base).isFalse;
      check(base.copyWith(visualCasesComma: true) == base).isFalse;
      check(base.copyWith(spaceEscapesBlock: true) == base).isFalse;
    });
  });

  group('visual Left/Right into the top slot', () {
    final document = _fractionDoc();
    final beforeFraction = MathPosition(offset: 1);
    final afterFraction = MathPosition(offset: 2);
    final numeratorStart = MathPosition(
      slotPath: [SlotSegment('f', 0)],
      offset: 0,
    );
    final numeratorEnd = MathPosition(
      slotPath: [SlotSegment('f', 0)],
      offset: 1,
    );
    final denominatorStart = MathPosition(
      slotPath: [SlotSegment('f', 1)],
      offset: 0,
    );
    final denominatorEnd = MathPosition(
      slotPath: [SlotSegment('f', 1)],
      offset: 1,
    );

    test('Right enters the numerator and exits past the fraction', () {
      check(
        moveRight(document, beforeFraction, intoTopSlot: true),
      ).equals(numeratorStart);
      check(
        moveRight(document, numeratorEnd, intoTopSlot: true),
      ).equals(afterFraction);
    });

    test('Left into a fraction goes up into the numerator', () {
      check(
        moveLeft(document, afterFraction, intoTopSlot: true),
      ).equals(numeratorEnd);
      check(
        moveLeft(document, numeratorStart, intoTopSlot: true),
      ).equals(beforeFraction);
    });

    test('the denominator is skipped from outside but walked inside', () {
      // From outside, no horizontal step lands in the denominator.
      check(
        moveRight(document, numeratorEnd, intoTopSlot: true),
      ).equals(afterFraction);
      check(
        moveLeft(document, denominatorStart, intoTopSlot: true),
      ).equals(beforeFraction);
      // Already inside, horizontal steps stay in the denominator.
      check(
        moveRight(document, denominatorStart, intoTopSlot: true),
      ).equals(denominatorEnd);
      check(
        moveRight(document, denominatorEnd, intoTopSlot: true),
      ).equals(afterFraction);
      check(
        moveLeft(document, denominatorEnd, intoTopSlot: true),
      ).equals(denominatorStart);
    });

    test('the default linear walk is unchanged', () {
      check(moveRight(document, beforeFraction)).equals(numeratorStart);
      check(moveRight(document, numeratorEnd)).equals(denominatorStart);
      check(moveLeft(document, afterFraction)).equals(denominatorEnd);
    });

    test('extend selection uses the visual step', () {
      final selection = moveRightSelection(
        document,
        MathSelection.collapsed(numeratorEnd),
        extend: true,
        intoTopSlot: true,
      );
      check(selection.base).equals(numeratorEnd);
      check(selection.extent).equals(afterFraction);
    });
  });

  group('sum/product lower-limit prefill', () {
    test('the _ rule prefills n= for a summation under the policy', () {
      final document = MathDocument(
        root: MathSlot([BigOpNode(id: 'sum', operator: r'\sum')]),
      );
      final state = _stateAt(document, MathPosition(offset: 1));
      final next = SmartInput.applyCharacter(
        state,
        '_',
        ids: SequentialIdGenerator(),
        policy: const MathConstructPolicy(prefillSumLowerLimit: true),
      );
      final op = next.document.root.children.single as BigOpNode;
      check(
        op.lower!.children.map((n) => (n as SymbolNode).value).toList(),
      ).deepEquals(['n', '=']);
      check(
        next.selection.extent,
      ).equals(MathPosition(slotPath: [SlotSegment('sum', 0)], offset: 2));
      check(next.document.toLatex()).equals(r'\sum_{n=}');
    });

    test('the _ rule leaves the lower limit empty by default', () {
      final document = MathDocument(
        root: MathSlot([BigOpNode(id: 'sum', operator: r'\sum')]),
      );
      final state = _stateAt(document, MathPosition(offset: 1));
      final next = SmartInput.applyCharacter(
        state,
        '_',
        ids: SequentialIdGenerator(),
      );
      final op = next.document.root.children.single as BigOpNode;
      check(op.lower!.isEmpty).isTrue;
      check(next.selection.extent.offset).equals(0);
    });

    test('integrals are not prefilled', () {
      final document = MathDocument(
        root: MathSlot([BigOpNode(id: 'int', operator: r'\int')]),
      );
      final state = _stateAt(document, MathPosition(offset: 1));
      final next = SmartInput.applyCharacter(
        state,
        '_',
        ids: SequentialIdGenerator(),
        policy: const MathConstructPolicy(prefillSumLowerLimit: true),
      );
      final op = next.document.root.children.single as BigOpNode;
      check(op.lower!.isEmpty).isTrue;
    });

    test('a command-mode commit prefills and lands after n=', () {
      var state = startCommand(
        _stateAt(MathDocument(), MathPosition(offset: 0)),
        ids: SequentialIdGenerator(),
      );
      state = appendToCommand(state, 'sum');
      final next = commitCommand(
        state,
        ids: SequentialIdGenerator(),
        prefillSumLowerLimit: true,
      );
      check(next.document.toLatex()).equals(r'\sum_{n=}');
      check(next.selection.extent.offset).equals(2);
      check(next.selection.extent.slotPath.length).equals(1);
    });

    test('a command-mode commit without the policy stays empty', () {
      var state = startCommand(
        _stateAt(MathDocument(), MathPosition(offset: 0)),
        ids: SequentialIdGenerator(),
      );
      state = appendToCommand(state, 'sum');
      final next = commitCommand(state, ids: SequentialIdGenerator());
      check(next.document.toLatex()).equals(r'\sum_{}');
      check(next.selection.extent.offset).equals(0);
    });

    test('decoded sums are never prefilled (lossless loading)', () {
      final document = LatexCodec.decode(r'\sum');
      check(document.toLatex()).equals(r'\sum');
    });
  });

  group('matrix placeholder growth and pruning', () {
    MatrixNode matrix(String env, List<List<String>> cells) => MatrixNode(
      id: 'm',
      environment: env,
      rows: [
        for (var r = 0; r < cells.length; r++)
          [
            for (var c = 0; c < cells[r].length; c++)
              cells[r][c].isEmpty
                  ? MathSlot.empty
                  : MathSlot([
                      _symbol('s$r$c', cells[r][c], SymbolKind.variable),
                    ]),
          ],
      ],
    );

    MathPosition cellCaret(int row, int col, int offset) {
      // Row-major slot index for a two-column grid in these fixtures is
      // computed from the matrix under test by the callers via slotIndex.
      return MathPosition(
        slotPath: [SlotSegment('m', row * 2 + col)],
        offset: offset,
      );
    }

    test('typing content in the last cell grows a placeholder row+column', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b'],
            ['c', 'd'],
          ]),
        ]),
      );
      final state = _stateAt(document, cellCaret(1, 1, 1));
      final grown = MatrixEditing.ensurePlaceholders(state);
      final grownMatrix = grown.document.root.children.single as MatrixNode;
      check(grownMatrix.rows.length).equals(3);
      check(grownMatrix.rows.every((row) => row.length == 3)).isTrue;
      check(grownMatrix.rows[2].every((cell) => cell.isEmpty)).isTrue;
      check(grownMatrix.rows.every((row) => row[2].isEmpty)).isTrue;
      check(grownMatrix.rows[1][1].children.single.id).equals('s11');
      // The caret stays in the same cell, whose row-major index moved from 3
      // to 4 because the first row gained a cell.
      check(grown.selection.isCollapsed).isTrue;
      check(grown.selection.extent.offset).equals(1);
      check(
        slotAtPath(
          grown.document,
          grown.selection.extent.slotPath,
        ).children.single.id,
      ).equals('s11');
    });

    test('pruning removes the placeholders again', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b', ''],
            ['c', 'd', ''],
            ['', '', ''],
          ]),
        ]),
      );
      final state = _stateAt(document, MathPosition(offset: 0));
      final pruned = MatrixEditing.pruneMatrixById(state, 'm');
      final prunedMatrix = pruned.document.root.children.single as MatrixNode;
      check(prunedMatrix.rows.length).equals(2);
      check(prunedMatrix.rows.every((row) => row.length == 2)).isTrue;
      check(prunedMatrix.rows[1][1].children.single.id).equals('s11');
    });

    test('an already tight matrix is a no-op', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b'],
            ['c', 'd'],
          ]),
        ]),
      );
      final state = _stateAt(document, MathPosition(offset: 0));
      final pruned = MatrixEditing.pruneMatrixById(state, 'm');
      check(identical(pruned.document, state.document)).isTrue;
    });

    test('growth is a no-op while the trailing row/column are empty', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            [''],
          ]),
        ]),
      );
      final state = _stateAt(
        document,
        MathPosition(slotPath: [SlotSegment('m', 0)], offset: 0),
      );
      check(identical(MatrixEditing.ensurePlaceholders(state), state)).isTrue;
    });

    test('cases grows and prunes rows only', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('cases', [
            ['a', 'b'],
          ]),
        ]),
      );
      final state = _stateAt(document, cellCaret(0, 1, 1));
      final grown = MatrixEditing.ensurePlaceholders(state);
      final grownMatrix = grown.document.root.children.single as MatrixNode;
      check(grownMatrix.rows.length).equals(2);
      check(grownMatrix.rows.every((row) => row.length == 2)).isTrue;

      final pruned = MatrixEditing.pruneMatrixById(grown, 'm');
      final prunedMatrix = pruned.document.root.children.single as MatrixNode;
      check(prunedMatrix.rows.length).equals(1);
      check(prunedMatrix.rows.single.length).equals(2);
    });

    test('growth outside a matrix is a no-op', () {
      final state = _stateAt(MathDocument(), MathPosition(offset: 0));
      check(identical(MatrixEditing.ensurePlaceholders(state), state)).isTrue;
    });

    // Growth is gated on the caret cell.
    test('no growth when the caret is not in the last row/column', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b'],
            ['c', 'd'],
          ]),
        ]),
      );
      final state = _stateAt(document, cellCaret(0, 0, 1));
      check(identical(MatrixEditing.ensurePlaceholders(state), state)).isTrue;
    });

    test('caret in the last row only grows a row, not a column', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b'],
            ['c', 'd'],
          ]),
        ]),
      );
      final state = _stateAt(document, cellCaret(1, 0, 1));
      final grown = MatrixEditing.ensurePlaceholders(state);
      final grownMatrix = grown.document.root.children.single as MatrixNode;
      check(grownMatrix.rows.length).equals(3);
      check(grownMatrix.rows.every((row) => row.length == 2)).isTrue;
    });

    // Pruning must never strand an endpoint.
    test('prune remaps a base inside a pruned cell to the last survivor', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b', ''],
            ['c', 'd', ''],
            ['', '', ''],
          ]),
        ]),
      );
      // Base in the grown placeholder cell (3x3 slot 8), extent outside.
      final state = EditorState(
        document: document,
        selection: MathSelection(
          base: MathPosition(slotPath: [SlotSegment('m', 8)], offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      final pruned = MatrixEditing.pruneMatrixById(state, 'm');
      final prunedMatrix = pruned.document.root.children.single as MatrixNode;
      check(prunedMatrix.rows.length).equals(2);
      // 2x2 last cell is slotIndex 3; the outside extent is untouched.
      check(
        pruned.selection.base,
      ).equals(MathPosition(slotPath: [SlotSegment('m', 3)], offset: 0));
      check(pruned.selection.extent).equals(MathPosition(offset: 1));
    });

    test('prune remaps shifted surviving cells to their new index', () {
      final document = MathDocument(
        root: MathSlot([
          matrix('pmatrix', [
            ['a', 'b', ''],
            ['c', 'd', ''],
          ]),
        ]),
      );
      // Base in row 1 col 0 of the 3-col grid (slotIndex 3, offset 1).
      final state = EditorState(
        document: document,
        selection: MathSelection.collapsed(
          MathPosition(slotPath: [SlotSegment('m', 3)], offset: 1),
        ),
      );
      final pruned = MatrixEditing.pruneMatrixById(state, 'm');
      // 2-col grid: row1col0 is slotIndex 2, offset preserved.
      check(
        pruned.selection.extent,
      ).equals(MathPosition(slotPath: [SlotSegment('m', 2)], offset: 1));
    });
  });

  group('digit grouping boundaries', () {
    Set<int> boundariesOf(String latex) =>
        KatexLowering.digitGroupingBoundaries(LatexCodec.decode(latex).root);

    test('groups the whole part every three digits from the right', () {
      check(boundariesOf('1234')).deepEquals({1});
      check(boundariesOf('1234567')).deepEquals({1, 4});
      check(boundariesOf('123')).deepEquals(<int>{});
      check(boundariesOf('123456')).deepEquals({3});
    });

    test('the fractional part is never grouped', () {
      check(boundariesOf('1234.5678')).deepEquals({1});
      check(boundariesOf('0.123456')).deepEquals(<int>{});
    });

    test('multiple decimal points disable grouping for the run', () {
      check(boundariesOf('12.34.5678')).deepEquals(<int>{});
    });

    test('a space symbol disables grouping for the run', () {
      final slot = MathSlot([
        _symbol('1', '1', SymbolKind.number),
        _symbol('2', '2', SymbolKind.number),
        _symbol('3', '3', SymbolKind.number),
        _symbol('4', '4', SymbolKind.number),
        _symbol('sp', ' ', SymbolKind.text),
        _symbol('5', '5', SymbolKind.number),
        _symbol('6', '6', SymbolKind.number),
        _symbol('7', '7', SymbolKind.number),
        _symbol('8', '8', SymbolKind.number),
      ]);
      check(KatexLowering.digitGroupingBoundaries(slot)).deepEquals(<int>{});
    });

    test('a script on a digit does not break the run', () {
      final document = LatexCodec.decode(r'1234^2');
      check(
        KatexLowering.digitGroupingBoundaries(document.root),
      ).deepEquals({1});
    });

    test('grouping is display only: LaTeX and node count delta', () {
      final document = LatexCodec.decode('1234567');
      final plain = KatexLowering.lower(document);
      final grouped = KatexLowering.lower(document, groupDigits: true);
      check(grouped.length).equals(plain.length + 2);
      check(document.toLatex()).equals('1234567');
    });
  });

  group('visual cases comma', () {
    test('paints a comma per two-cell row without serializing it', () {
      final document = LatexCodec.decode(
        r'\begin{cases}x&x>0\\-x&x\le0\end{cases}',
      );
      final comma = KatexLowering.lower(document, visualCasesComma: true);
      // LeftRightNode > ArrayNode > first-row value cell > OrdGroup body
      // gains the painted comma symbol on every two-cell row.
      final array =
          (comma.single as LeftRightParseNode).body.single as ArrayParseNode;
      for (final row in array.body) {
        final group =
            (row.first as StylingParseNode).body.single as OrdGroupParseNode;
        check(
          group.body.any((node) => node is SymbolParseNode && node.text == ','),
        ).isTrue;
      }
      check(
        document.toLatex(),
      ).equals(r'\begin{cases}x&x>0\\-x&x\le0\end{cases}');
    });

    test('an empty value cell gains no comma', () {
      final document = LatexCodec.decode(r'\begin{cases}&x>0\end{cases}');
      final comma = KatexLowering.lower(document, visualCasesComma: true);
      final array =
          (comma.single as LeftRightParseNode).body.single as ArrayParseNode;
      final group =
          (array.body.first.first as StylingParseNode).body.single
              as OrdGroupParseNode;
      check(
        group.body.any((node) => node is SymbolParseNode && node.text == ','),
      ).isFalse;
    });

    test('single-cell cases rows gain no comma', () {
      final document = LatexCodec.decode(r'\begin{cases}x\end{cases}');
      final plain = KatexLowering.lower(document);
      final comma = KatexLowering.lower(document, visualCasesComma: true);
      check(comma.length).equals(plain.length);
    });
  });
}
