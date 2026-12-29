/// Raw-source session conversion, validation, commit and cancel.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

EditorState _rawState(
  String source, {
  List<SlotSegment> path = const <SlotSegment>[],
  int index = 0,
}) {
  final slot = MathSlot(<MathNode>[
    for (var i = 0; i < index; i++)
      SymbolNode(id: 'before$i', value: 'x', kind: SymbolKind.variable),
    RawLatexNode(id: 'raw', latex: source),
    SymbolNode(id: 'after', value: 'y', kind: SymbolKind.variable),
  ]);
  final document = path.isEmpty
      ? MathDocument(root: slot)
      : MathDocument(
          root: MathSlot(<MathNode>[
            FractionNode(
              id: 'fraction',
              numerator: slot,
              denominator: MathSlot(<MathNode>[
                SymbolNode(id: 'den', value: 'z', kind: SymbolKind.variable),
              ]),
            ),
          ]),
        );
  return EditorState(
    document: document,
    selection: MathSelection(
      base: MathPosition(slotPath: path, offset: index),
      extent: MathPosition(slotPath: path, offset: index + 1),
    ),
  );
}

RawLatexEditSession _start(EditorState state) {
  final session = RawLatexEditSession.start(
    state: state,
    nodeId: 'raw',
    ids: SequentialIdGenerator(),
  );
  check(session).isNotNull();
  return session!;
}

MathSelection _fullSelection(RawLatexEditSession session, String source) =>
    MathSelection(
      base: MathPosition(slotPath: session.textPath, offset: 0),
      extent: MathPosition(
        slotPath: session.textPath,
        offset: source.characters.length,
      ),
    );

TextNode _text(EditorState state) {
  TextNode? visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is TextNode && node.id == 'raw') return node;
      for (final child in node.slots) {
        final found = visit(child);
        if (found != null) return found;
      }
    }
    return null;
  }

  final text = visit(state.document.root);
  if (text == null) throw StateError('Expected transient raw text');
  return text;
}

List<String> _ids(MathDocument document) {
  final result = <String>[];
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      result.add(node.id);
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(document.root);
  return result;
}

void main() {
  group('raw source representation', () {
    test('splits Unicode graphemes and assigns fresh symbol ids', () {
      const sources = <String>['e\u0301', '👩‍💻', '🇺🇳', '👍🏽', 'क्'];
      for (final source in sources) {
        final state = _rawState(source);
        final session = _start(state);
        final text = _text(session.transientState);
        check(text.id).equals('raw');
        check(text.body.children.map((node) => (node as SymbolNode).value))
            .deepEquals(source.characters.toList());
        check(text.body.children.every((node) => node is SymbolNode)).isTrue;
        check(
          text.body.children.every(
            (node) => (node as SymbolNode).kind == SymbolKind.text,
          ),
        ).isTrue;
        check(session.sourceIn(session.transientState)).equals(source);
        check(_ids(session.transientState.document).toSet().length)
            .equals(_ids(session.transientState.document).length);
        check(session.baseline).equals(state);
      }
    });

    test('preserves special source characters without editor markers', () {
      const source = r'\%_{}^ $#&~';
      final session = _start(_rawState(source));
      final text = _text(session.transientState);
      check(text.body.children.map((node) => (node as SymbolNode).value))
          .deepEquals(source.characters.toList());
      check(session.sourceIn(session.transientState)).equals(source);
      check(session.transientState.document.toLatex().contains('ZZMEB'))
          .isFalse;
      final decoded = mathDocumentFromLatex(
        session.transientState.document.toLatex(),
      );
      check(decoded.equalsIgnoringIds(session.transientState.document)).isTrue;
    });

    test(
      'requires an exactly selected raw node and accepts reverse ranges',
      () {
        final state = _rawState(r'\mathbf{x}');
        check(
          RawLatexEditSession.start(
            state: EditorState(
              document: state.document,
              selection: MathSelection.collapsed(MathPosition(offset: 1)),
            ),
            nodeId: 'raw',
            ids: SequentialIdGenerator(),
          ),
        ).isNull;
        check(
          RawLatexEditSession.start(
            state: state,
            nodeId: 'missing',
            ids: SequentialIdGenerator(),
          ),
        ).isNull;
        final reverse = EditorState(
          document: state.document,
          selection: MathSelection(
            base: MathPosition(offset: 1),
            extent: MathPosition(offset: 0),
          ),
        );
        check(_start(reverse).source).equals(r'\mathbf{x}');
      },
    );

    test('validates source selections independently from session state', () {
      final session = _start(_rawState('abc'));
      final state = session.transientState;
      check(session.isValid(state)).isTrue;
      check(session.isSelectionValid(state)).isTrue;
      check(
        session.isSelectionValid(
          state,
          MathSelection.collapsed(
            MathPosition(slotPath: session.textPath, offset: 2),
          ),
        ),
      ).isTrue;
      check(
        session.isSelectionValid(
          state,
          MathSelection.collapsed(MathPosition(offset: 0)),
        ),
      ).isFalse;
      check(
        session.isSelectionValid(
          state,
          MathSelection.collapsed(
            MathPosition(slotPath: session.textPath, offset: 4),
          ),
        ),
      ).isFalse;
    });
  });

  group('raw source commit', () {
    test('decodes valid structure and reuses the original raw root id', () {
      final session = _start(_rawState(r'\mathbf{x}'));
      final applied = session.apply(
        session.transientState,
        r'\frac{a}{b}+\sqrt{c}',
        selection: _fullSelection(session, r'\frac{a}{b}+\sqrt{c}'),
        ids: SequentialIdGenerator(start: 20),
      )!;
      final committed = session.commit(
        applied,
        ids: SequentialIdGenerator(start: 40),
      )!;
      check(committed.changed).isTrue;
      check(committed.state.document.root.children.length).equals(4);
      check(committed.state.document.root.children[0].id).equals('raw');
      check(committed.state.document.root.children[0]).isA<FractionNode>();
      check(committed.state.selection).equals(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 3),
        ),
      );
      final ids = _ids(committed.state.document);
      check(ids.toSet().length).equals(ids.length);
    });

    test(
      'invalid source becomes an exact raw fallback with the original id',
      () {
        final session = _start(_rawState(r'\mathbf{x}'));
        const invalid = r'\definitelyNotACommand{';
        final applied = session.apply(
          session.transientState,
          invalid,
          selection: _fullSelection(session, invalid),
          ids: SequentialIdGenerator(),
        )!;
        final committed = session.commit(
          applied,
          ids: SequentialIdGenerator(),
        )!;
        final fallback = committed.state.document.root.children[0];
        check(fallback).isA<RawLatexNode>();
        check(fallback.id).equals('raw');
        check((fallback as RawLatexNode).latex).equals(invalid);
        check(committed.state.selection).equals(
          MathSelection(
            base: MathPosition(offset: 0),
            extent: MathPosition(offset: 1),
          ),
        );
      },
    );

    test('unchanged commit and cancel restore the exact baseline', () {
      final state = _rawState(r'\mathbf{x}', index: 1);
      final session = _start(state);
      final unchanged = session.commit(
        session.transientState,
        ids: SequentialIdGenerator(),
      )!;
      check(unchanged.changed).isFalse;
      check(identical(unchanged.state, state)).isTrue;
      check(identical(session.cancel(), state)).isTrue;
    });

    test('empty commit removes only the target and collapses after it', () {
      final state = _rawState(r'\mathbf{x}', index: 1);
      final session = _start(state);
      final applied = session.apply(
        session.transientState,
        '',
        ids: SequentialIdGenerator(),
      )!;
      final committed = session.commit(applied, ids: SequentialIdGenerator())!;
      check(committed.state.document.root.children.length).equals(2);
      check(committed.state.document.root.children[0].id).equals('before0');
      check(committed.state.document.root.children[1].id).equals('after');
      check(committed.state.selection)
          .equals(MathSelection.collapsed(MathPosition(offset: 1)));
    });

    test('non-empty zero-node source keeps an exact raw fallback', () {
      for (final source in <String>['% comment only', '   ', '\n\t']) {
        final session = _start(_rawState(r'\mathbf{x}'));
        final applied = session.apply(
          session.transientState,
          source,
          ids: SequentialIdGenerator(),
        )!;
        final committed = session.commit(
          applied,
          ids: SequentialIdGenerator(),
        )!;
        final fallback = committed.state.document.root.children.first;
        check(fallback).isA<RawLatexNode>();
        check(fallback.id).equals('raw');
        check((fallback as RawLatexNode).latex).equals(source);
        check(committed.state.document.root.children.last.id).equals('after');
      }
    });

    test(
      'collapsed source caret lands immediately after replacement roots',
      () {
        final session = _start(_rawState(r'\mathbf{x}'));
        final applied = session.apply(
          session.transientState,
          'a+b',
          selection: MathSelection.collapsed(
            MathPosition(slotPath: session.textPath, offset: 3),
          ),
          ids: SequentialIdGenerator(),
        )!;
        final committed = session.commit(
          applied,
          ids: SequentialIdGenerator(),
        )!;
        check(committed.state.selection)
            .equals(MathSelection.collapsed(MathPosition(offset: 3)));
      },
    );

    test('nested raw commit stays in its immediate parent slot', () {
      final state = _rawState(
        r'\mathbf{x}',
        path: <SlotSegment>[SlotSegment('fraction', 0)],
      );
      final session = _start(state);
      final applied = session.apply(
        session.transientState,
        'a+b',
        selection: _fullSelection(session, 'a+b'),
        ids: SequentialIdGenerator(),
      )!;
      final committed = session.commit(applied, ids: SequentialIdGenerator())!;
      final fraction =
          committed.state.document.root.children.single as FractionNode;
      check(fraction.numerator.children.length).equals(4);
      check(fraction.numerator.children.first.id).equals('raw');
      check(fraction.denominator.children.single.id).equals('den');
      check(committed.state.selection).equals(
        MathSelection(
          base: MathPosition(
            slotPath: <SlotSegment>[SlotSegment('fraction', 0)],
            offset: 0,
          ),
          extent: MathPosition(
            slotPath: <SlotSegment>[SlotSegment('fraction', 0)],
            offset: 3,
          ),
        ),
      );
    });
  });

  group('stale session validation', () {
    test('replacement, malformed text and duplicate ids invalidate safely', () {
      final session = _start(_rawState('abc'));
      final replacement = _rawState('other').document;
      check(
        session.isValid(
          EditorState(
            document: replacement,
            selection: session.transientState.selection,
          ),
        ),
      ).isFalse;
      check(
        session.sourceIn(
          EditorState(
            document: replacement,
            selection: session.transientState.selection,
          ),
        ),
      ).isNull;

      final malformed = TextNode(
        id: 'raw',
        body: MathSlot(<MathNode>[
          SymbolNode(id: 'bad', value: 'a', kind: SymbolKind.variable),
        ]),
      );
      final malformedState = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[malformed])),
        selection: session.transientState.selection,
      );
      check(session.isValid(malformedState)).isFalse;
      check(session.apply(malformedState, 'x', ids: SequentialIdGenerator()))
          .isNull;
      check(session.commit(malformedState, ids: SequentialIdGenerator()))
          .isNull;

      final duplicate = MathDocument(
        root: MathSlot(<MathNode>[
          _text(session.transientState),
          _text(session.transientState),
        ]),
      );
      check(
        session.isValid(
          EditorState(
            document: duplicate,
            selection: session.transientState.selection,
          ),
        ),
      ).isFalse;
    });

    test(
      'moving the target or splitting one grapheme invalidates the session',
      () {
        final session = _start(_rawState('abc'));
        final moved = MathDocument(
          root: MathSlot(<MathNode>[
            SymbolNode(id: 'first', value: 'x', kind: SymbolKind.variable),
            _text(session.transientState),
          ]),
        );
        check(
          session.isValid(
            EditorState(
              document: moved,
              selection: session.transientState.selection,
            ),
          ),
        ).isFalse;

        final split = TextNode(
          id: 'raw',
          body: MathSlot(<MathNode>[
            SymbolNode(id: 'e', value: 'e', kind: SymbolKind.text),
            SymbolNode(id: 'mark', value: '\u0301', kind: SymbolKind.text),
          ]),
        );
        check(
          session.isValid(
            EditorState(
              document: MathDocument(root: MathSlot(<MathNode>[split])),
              selection: session.transientState.selection,
            ),
          ),
        ).isFalse;
      },
    );

    test('apply rejects an invalid selection without mutating the input', () {
      final session = _start(_rawState('abc'));
      final state = session.transientState;
      final invalid = MathSelection.collapsed(
        MathPosition(slotPath: session.textPath, offset: 99),
      );
      check(
        session.apply(
          state,
          'x',
          selection: invalid,
          ids: SequentialIdGenerator(),
        ),
      ).isNull;
      check(session.sourceIn(state)).equals('abc');
    });
  });
}
