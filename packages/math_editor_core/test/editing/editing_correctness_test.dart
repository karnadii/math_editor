import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, MatrixEditing, SmartInput, UndoStack;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
import 'package:math_editor_core/src/selection/vertical_navigation.dart';
import 'package:test/test.dart';

SequentialIdGenerator _ids() => SequentialIdGenerator();

EditorState _state(List<MathNode> children) => EditorState(
  document: MathDocument(root: MathSlot(children)),
  selection: MathSelection.collapsed(MathPosition(offset: children.length)),
);

MathSlot _slot(List<MathNode> children) => MathSlot(children);

List<MathNode> _letters(String text) => <MathNode>[
  for (final code in text.codeUnits)
    SymbolNode(
      id: String.fromCharCode(code),
      value: String.fromCharCode(code),
      kind: SymbolKind.variable,
    ),
];

void main() {
  group('matrix operations target the innermost grid', () {
    test('locate returns the nested matrix, not the outer one', () {
      final inner = MatrixNode(
        id: 'inner',
        environment: 'pmatrix',
        rows: <List<MathSlot>>[
          <MathSlot>[_slot(_letters('a'))],
        ],
      );
      final outer = MatrixNode(
        id: 'outer',
        environment: 'pmatrix',
        rows: <List<MathSlot>>[
          <MathSlot>[
            _slot(<MathNode>[inner]),
          ],
        ],
      );
      final state = EditorState(
        document: MathDocument(root: _slot(<MathNode>[outer])),
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[
              const SlotSegment('outer', 0),
              const SlotSegment('inner', 0),
            ],
            offset: 1,
          ),
        ),
      );
      final located = MatrixEditing.locate(state);
      check(located).isNotNull;
      check(located!.matrix.id).equals('inner');
    });
  });

  group('Left/Right collapse a selection', () {
    test('Right collapses to the extent, Left to the base', () {
      final document = MathDocument(root: _slot(_letters('abc')));
      final selection = MathSelection(
        base: MathPosition(offset: 1),
        extent: MathPosition(offset: 3),
      );
      final right = EditorActions.moveRight(
        EditorState(document: document, selection: selection),
      );
      check(right.selection.isCollapsed).isTrue;
      check(right.selection.extent.offset).equals(3);
      final left = EditorActions.moveLeft(
        EditorState(document: document, selection: selection),
      );
      check(left.selection.isCollapsed).isTrue;
      check(left.selection.extent.offset).equals(1);
    });
  });

  group('scripts attach after the later selection end', () {
    test('a backward selection over abc attaches after c', () {
      final state = EditorState(
        document: MathDocument(root: _slot(_letters('abc'))),
        selection: MathSelection(
          base: MathPosition(offset: 3),
          extent: MathPosition(offset: 1),
        ),
      );
      final result = SmartInput.applyScript(
        state,
        superscript: true,
        ids: _ids(),
      );
      // Refutation: the normalised extent is already the later end, so the
      // script attaches after c (abc^{}), not after a (a^{}bc).
      check(result.document.root.children.length).equals(4);
      check(result.document.root.children.last).isA<ScriptNode>();
    });
  });

  group('symbols are classified consistently', () {
    test('NaN, Infinity, exponents and negatives are not numbers', () {
      for (final value in <String>['NaN', 'Infinity', '1e3', '-5']) {
        final node =
            EditorActions.insertSymbol(
                  _state(<MathNode>[]),
                  value,
                ).document.root.children.single
                as SymbolNode;
        check(node.kind, because: value).equals(SymbolKind.variable);
      }
    });
  });

  group('undo coalescing is anchored and bounded', () {
    test('a long run of spaced edits forms multiple undo steps', () {
      var now = DateTime(2026, 1, 1);
      final stack = UndoStack(
        coalesceWindow: const Duration(milliseconds: 500),
        clock: () => now,
      );
      final state = _state(<MathNode>[]);
      for (var i = 0; i < 100; i++) {
        stack.push(state, coalescible: true);
        now = now.add(const Duration(milliseconds: 400));
      }
      check(stack.undoDepth > 1).isTrue;
    });
  });

  group('unknown commands are not fuzzy-committed', () {
    test(r'\hat does not commit \heartsuit without a pick', () {
      final state = _state(<MathNode>[]);
      final buffer = startCommand(state, ids: _ids());
      final appended = appendToCommand(buffer, 'hat');
      final committed = commitCommand(appended, ids: _ids());
      final latex = LatexCodec.encode(committed.document);
      check(latex.contains(r'\heartsuit')).isFalse;
    });
  });

  group('Up/Down bubbles out of a stacked slot', () {
    test('up from an inner fraction numerator reaches an outer slot', () {
      final inner = FractionNode(
        id: 'inner',
        numerator: _slot(_letters('a')),
        denominator: _slot(_letters('b')),
      );
      final outer = FractionNode(
        id: 'outer',
        numerator: _slot(<MathNode>[inner]),
        denominator: _slot(_letters('c')),
      );
      final from = MathPosition(
        slotPath: <SlotSegment>[
          const SlotSegment('outer', 0),
          const SlotSegment('inner', 0),
        ],
        offset: 1,
      );
      final candidates = verticalCandidates(
        MathDocument(root: _slot(<MathNode>[outer])),
        from,
        up: true,
      );
      check(candidates).isNotEmpty;
    });
  });

  group('a balanced delimiter group is one term', () {
    test('a+(b)/ wraps the whole group, not just b', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
        SymbolNode(id: 'plus', value: '+', kind: SymbolKind.operator),
        SymbolNode(id: 'open', value: '(', kind: SymbolKind.open),
        SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
        SymbolNode(id: 'close', value: ')', kind: SymbolKind.close),
      ]);
      final result = SmartInput.wrapTermInFraction(state, ids: _ids());
      check(LatexCodec.encode(result.document)).equals(r'a+\frac{(b)}{}');
    });
  });

  group('duplicate ids are rejected', () {
    test('inserting a node with an existing id throws in debug', () {
      final state = _state(_letters('a'));
      final duplicate = SymbolNode(
        id: 'a',
        value: 'b',
        kind: SymbolKind.variable,
      );
      var threw = false;
      try {
        EditorActions.insertNode(state, duplicate);
      } on AssertionError {
        threw = true;
      }
      check(threw).isTrue;
    });
  });
}
