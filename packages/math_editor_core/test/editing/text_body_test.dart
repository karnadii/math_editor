/// Math never lands inside a `\text{…}` body, where LaTeX rejects it.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, MatrixEditing, isInTextBody, leaveTextBody;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// `a\text{hi}b` with a caret after the `h`, or the whole word selected.
EditorState _inText({bool selected = false}) {
  final document = MathDocument(
    root: MathSlot(<MathNode>[
      SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
      TextNode(
        id: 't',
        body: MathSlot(<MathNode>[
          SymbolNode(id: 'h', value: 'h', kind: SymbolKind.text),
          SymbolNode(id: 'i', value: 'i', kind: SymbolKind.text),
        ]),
      ),
      SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
    ]),
  );
  MathPosition at(int offset) => MathPosition(
    slotPath: <SlotSegment>[SlotSegment('t', 0)],
    offset: offset,
  );
  return EditorState(
    document: document,
    selection: selected
        ? MathSelection(base: at(0), extent: at(2))
        : MathSelection.collapsed(at(1)),
  );
}

void main() {
  test('isInTextBody follows the path, not only its last segment', () {
    final state = _inText();
    check(isInTextBody(state.document, state.selection.extent.slotPath)).isTrue;
    check(isInTextBody(state.document, const <SlotSegment>[])).isFalse;
    check(
      isInTextBody(state.document, <SlotSegment>[SlotSegment('gone', 0)]),
    ).isFalse;
  });

  test('leaveTextBody puts the caret just after the text', () {
    for (final state in <EditorState>[_inText(), _inText(selected: true)]) {
      final outside = leaveTextBody(state);
      check(outside.document).equals(state.document);
      check(
        outside.selection,
      ).equals(MathSelection.collapsed(MathPosition(offset: 2)));
      check(leaveTextBody(outside)).equals(outside);
    }
  });

  test('a structure or command goes after the text', () {
    final ids = SequentialIdGenerator(start: 100);
    final results = <String, EditorState>{
      r'a\text{hi}\frac{}{}b': EditorActions.insertNode(
        _inText(),
        FractionNode(
          id: 'f',
          numerator: MathSlot.empty,
          denominator: MathSlot.empty,
        ),
      ),
      r'a\text{hi}\alpha b': EditorActions.insertSymbol(
        _inText(),
        r'\alpha',
        ids: ids,
      ),
      r'a\text{hi}\begin{pmatrix}&\\&\end{pmatrix}b':
          MatrixEditing.insertMatrix(_inText(), 'pmatrix', 2, 2, ids: ids),
    };
    for (final MapEntry(key: latex, value: state) in results.entries) {
      check(state.document.toLatex()).equals(latex);
      check(() => mathDocumentFromLatex(latex)).returnsNormally();
    }
    check(
      EditorActions.wrapInFraction(
        _inText(selected: true),
        ids: ids,
      ).document.toLatex(),
    ).equals(r'a\text{hi}\frac{}{}b');
  });

  test('plain characters become text at the caret', () {
    final ids = SequentialIdGenerator(start: 100);
    var state = EditorActions.insertSymbol(_inText(), 'x', ids: ids);
    state = EditorActions.insertSymbol(state, r'\%', ids: ids);
    check(state.document.toLatex()).equals(r'a\text{hx\%i}b');
    final body = (state.document.root.children[1] as TextNode).body;
    check(
      body.children.cast<SymbolNode>().map((node) => (node.value, node.kind)),
    ).deepEquals(<(String, SymbolKind)>[
      ('h', SymbolKind.text),
      ('x', SymbolKind.text),
      ('%', SymbolKind.text),
      ('i', SymbolKind.text),
    ]);
  });
}
