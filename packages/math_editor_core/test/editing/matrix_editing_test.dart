import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, MatrixEditing;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _emptyState() => EditorState(
  document: const MathDocument(),
  selection: MathSelection.collapsed(MathPosition(offset: 0)),
);

MatrixNode _onlyMatrix(EditorState state) =>
    state.document.root.children.single as MatrixNode;

void _checkCaretInCell(EditorState state, int cellIndex) {
  final location = MatrixEditing.locate(state);
  check(location, because: 'caret is inside a matrix cell').isNotNull();
  check(location!.cellIndex).equals(cellIndex);
  final slots = location.matrix.slots;
  check(cellIndex < slots.length).isTrue;
}

String _gridLatex(MatrixNode matrix) =>
    MathDocument(root: MathSlot([matrix])).toLatex();

String _latex(String environment, String body) =>
    '\\begin{$environment}$body\\end{$environment}';

/// Every grid environment runs the exact same editing tests.
const _environments = <String>[
  'pmatrix',
  'bmatrix',
  'cases',
  'aligned',
  'matrix',
];

void main() {
  group('MatrixNode model', () {
    test('slots flatten rows in row-major order', () {
      final matrix = MatrixNode(
        id: 'm',
        environment: 'pmatrix',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty, MathSlot.empty],
          <MathSlot>[MathSlot.empty],
        ],
      );
      check(matrix.slots.length).equals(3);
      check(matrix.environment).equals('pmatrix');
      check(matrix.rows.length).equals(2);
      check(matrix.rows.last.length).equals(1);
    });

    test('withSlot replaces one flattened cell and keeps identity', () {
      final a = MatrixNode(
        id: 'm',
        environment: 'matrix',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty, MathSlot.empty],
          <MathSlot>[MathSlot.empty, MathSlot.empty],
        ],
      );
      final replacement = MathSlot([
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
      ]);
      final updated = a.withSlot(2, replacement) as MatrixNode;
      check(updated.id).equals('m');
      check(updated.environment).equals('matrix');
      check(updated.slots[2]).equals(replacement);
      check(updated.slots[0]).equals(MathSlot.empty);
      check(updated.slots[3]).equals(MathSlot.empty);
      // The original is untouched.
      check(a.slots[2]).equals(MathSlot.empty);
    });

    test('structural equality and equalsIgnoringIds handle ragged rows', () {
      MatrixNode build(String id) => MatrixNode(
        id: id,
        environment: 'cases',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty],
          <MathSlot>[MathSlot.empty, MathSlot.empty],
        ],
      );
      final a = build('m');
      final b = build('m');
      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      final differentId = build('other');
      check(a.equalsIgnoringIds(differentId)).isTrue;
      check(a).not(.it()..equals(differentId));
    });
  });

  group('MatrixEditing', () {
    test(
      'insertMatrix creates an all-empty grid and enters the first cell',
      () {
        final state = MatrixEditing.insertMatrix(
          _emptyState(),
          'pmatrix',
          3,
          2,
        );
        final matrix = _onlyMatrix(state);
        check(matrix.environment).equals('pmatrix');
        check(matrix.rows.length).equals(3);
        check(matrix.rows.every((row) => row.length == 2)).isTrue;
        check(matrix.slots.every((cell) => cell.isEmpty)).isTrue;
        _checkCaretInCell(state, 0);
        check(_gridLatex(matrix)).equals(_latex('pmatrix', r'&\\&\\&'));
      },
    );

    for (final environment in _environments) {
      group(environment, () {
        test('addRow appends a full-width row below the caret', () {
          var state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            2,
          );
          final before = state;
          state = MatrixEditing.addRow(state);
          check(_onlyMatrix(state).rows.length).equals(3);
          check(_onlyMatrix(state).rows.last.length).equals(2);
          // A new row is inserted directly below the caret's row (row 0).
          _checkCaretInCell(state, 2);
          // Input state is unchanged (pure function).
          check(_onlyMatrix(before).rows.length).equals(2);
        });

        test('removeRow removes the caret row and keeps a valid caret', () {
          var state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            2,
          );
          state = MatrixEditing.addRow(state);
          check(_onlyMatrix(state).rows.length).equals(3);
          state = MatrixEditing.removeRow(state);
          check(_onlyMatrix(state).rows.length).equals(2);
          _checkCaretInCell(state, 2);
        });

        test('removeRow is a no-op on a single row', () {
          final state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            1,
            3,
          );
          check(MatrixEditing.removeRow(state)).equals(state);
        });

        test('addColumn widens every row and enters the new cell', () {
          var state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            2,
          );
          state = MatrixEditing.addColumn(state);
          final matrix = _onlyMatrix(state);
          check(matrix.rows.every((row) => row.length == 3)).isTrue;
          // The new cell lands right of the caret's column, at flattened index 1.
          _checkCaretInCell(state, 1);
          check(_gridLatex(matrix)).equals(_latex(environment, r'&&\\&&'));
        });

        test('removeColumn narrows every row and keeps a valid caret', () {
          var state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            3,
          );
          state = MatrixEditing.removeColumn(state);
          check(_onlyMatrix(state).rows.every((row) => row.length == 2)).isTrue;
          _checkCaretInCell(state, 0);
        });

        test('removeColumn is a no-op on a single column', () {
          final state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            3,
            1,
          );
          check(MatrixEditing.removeColumn(state)).equals(state);
        });

        test('nextCell and previousCell walk cells in row-major order', () {
          var state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            2,
          );
          _checkCaretInCell(state, 0);
          state = MatrixEditing.nextCell(state);
          _checkCaretInCell(state, 1);
          state = MatrixEditing.nextCell(state);
          _checkCaretInCell(state, 2);
          state = MatrixEditing.nextCell(state);
          _checkCaretInCell(state, 3);
          // Past the end is a no-op.
          check(MatrixEditing.nextCell(state)).equals(state);
          state = MatrixEditing.previousCell(state);
          _checkCaretInCell(state, 2);
          final matrix = _onlyMatrix(state);
          check(
            matrix.equalsIgnoringIds(
              MatrixNode(
                id: matrix.id,
                environment: environment,
                rows: <List<MathSlot>>[
                  <MathSlot>[MathSlot.empty, MathSlot.empty],
                  <MathSlot>[MathSlot.empty, MathSlot.empty],
                ],
              ),
            ),
          ).isTrue;
        });

        test('previousCell at the first cell is a no-op', () {
          final state = MatrixEditing.insertMatrix(
            _emptyState(),
            environment,
            2,
            2,
          );
          check(MatrixEditing.previousCell(state)).equals(state);
        });
      });
    }

    test('Tab placeholder jumps skip filled cells; nextCell enters them', () {
      final document = mathDocumentFromLatex(
        r'\begin{pmatrix}a&b\\&\end{pmatrix}',
      );
      final matrix = document.root.children.single as MatrixNode;
      final state = EditorState(
        document: document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 1,
          ),
        ),
      );
      // Tab goes to the first empty placeholder after the caret,
      // skipping the filled cell 1.
      final afterTab = EditorActions.jumpToNextPlaceholder(state);
      check(MatrixEditing.locate(afterTab)!.cellIndex).equals(2);
      // Dedicated cell movement is free to enter the filled cell.
      final afterNext = MatrixEditing.nextCell(state);
      check(MatrixEditing.locate(afterNext)!.cellIndex).equals(1);
    });

    test('structural grid edits use normalized extent while cell navigation '
        'uses the raw active extent', () {
      final document = mathDocumentFromLatex(
        r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      final matrix = document.root.children.single as MatrixNode;
      final state = EditorState(
        document: document,
        selection: MathSelection(
          base: MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 0)],
            offset: 0,
          ),
          extent: MathPosition(
            slotPath: <SlotSegment>[SlotSegment(matrix.id, 1)],
            offset: 0,
          ),
        ),
      );

      check(MatrixEditing.locate(state)!.cellIndex).equals(1);
      check(
        state.selection.normalized(document).extent,
      ).equals(MathPosition(offset: 1));
      check(MatrixEditing.addRow(state)).equals(state);
      check(MatrixEditing.removeRow(state)).equals(state);
      check(MatrixEditing.addColumn(state)).equals(state);
      check(MatrixEditing.removeColumn(state)).equals(state);

      final next = MatrixEditing.nextCell(state);
      check(MatrixEditing.locate(next)!.cellIndex).equals(2);
    });

    test('locate returns null outside a matrix', () {
      final state = EditorState(
        document: mathDocumentFromLatex(r'\frac{a}{b}'),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      check(MatrixEditing.locate(state)).isNull;
    });

    test('edits path-copy through a matrix nested in a fraction', () {
      final document = mathDocumentFromLatex(
        r'\frac{\begin{pmatrix}a&b\\c&d\end{pmatrix}}{x}',
      );
      final fraction = document.root.children.single as FractionNode;
      final matrix = fraction.numerator.children.single as MatrixNode;
      final state = EditorState(
        document: document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[
              SlotSegment(fraction.id, 0),
              SlotSegment(matrix.id, 0),
            ],
            offset: 1,
          ),
        ),
      );
      final edited = MatrixEditing.addRow(state);
      check(edited.document).not(.it()..equals(document));
      final newFraction = edited.document.root.children.single as FractionNode;
      check(newFraction.denominator).equals(fraction.denominator);
      final newMatrix = newFraction.numerator.children.single as MatrixNode;
      check(newMatrix.rows.length).equals(3);
      _checkCaretInCell(edited, 2);
    });

    test('ragged rows keep their shape when a column is added', () {
      final matrix = MatrixNode(
        id: 'm',
        environment: 'matrix',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty, MathSlot.empty],
          <MathSlot>[MathSlot.empty],
        ],
      );
      final state = EditorState(
        document: MathDocument(root: MathSlot([matrix])),
        selection: MathSelection.collapsed(
          MathPosition(slotPath: <SlotSegment>[SlotSegment('m', 0)], offset: 0),
        ),
      );
      final edited = MatrixEditing.addColumn(state);
      final result = _onlyMatrix(edited);
      check(result.rows[0].length).equals(3);
      check(result.rows[1].length).equals(2);
      _checkCaretInCell(edited, 1);
    });
  });
}
