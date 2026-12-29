import 'dart:io';

import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
import 'package:test/test.dart';

SequentialIdGenerator _ids() => SequentialIdGenerator();

List<MathNode> _letters(String text) => <MathNode>[
  for (final code in text.codeUnits)
    SymbolNode(
      id: String.fromCharCode(code),
      value: String.fromCharCode(code),
      kind: SymbolKind.variable,
    ),
];

EditorState _state(List<MathNode> children, {int? caret}) => EditorState(
  document: MathDocument(root: MathSlot(children)),
  selection: MathSelection.collapsed(
    MathPosition(offset: caret ?? children.length),
  ),
);

MathSlot _textBody(String value) => MathSlot(<MathNode>[
  for (final code in value.codeUnits)
    SymbolNode(
      id: 't_$code',
      value: String.fromCharCode(code),
      kind: SymbolKind.text,
    ),
]);

void main() {
  group('Backspace deletes a user-made selection', () {
    FractionNode buildFraction() => FractionNode(
      id: 'f',
      numerator: MathSlot(_letters('a')),
      denominator: MathSlot(_letters('b')),
    );

    test('a selected fraction is deleted, not unwrapped', () {
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[buildFraction()])),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      final result = SmartInput.backspace(state);
      check(
        result.document.root.isEmpty,
        because: 'latex ${result.document.toLatex()}',
      ).isTrue;
    });

    test('a selected sqrt is deleted, not unwrapped', () {
      final sqrt = RadicalNode(id: 'r', radicand: MathSlot(_letters('r')));
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[sqrt])),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      final result = SmartInput.backspace(state);
      check(
        result.document.root.isEmpty,
        because: 'latex ${result.document.toLatex()}',
      ).isTrue;
    });

    test('select-all plus Backspace clears a single-structure document', () {
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[buildFraction()])),
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      final result = SmartInput.backspace(state);
      check(result.document.root.isEmpty).isTrue;
    });

    test('a collapsed caret in a slot moves, then deletes one atom', () {
      final fraction = buildFraction();
      final state = EditorState(
        document: MathDocument(root: MathSlot(<MathNode>[fraction])),
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[const SlotSegment('f', 1)],
            offset: 0,
          ),
        ),
      );
      final stage1 = SmartInput.backspace(state);
      check(stage1.selection.isCollapsed).isTrue;
      check(stage1.document.root.children.single).isA<FractionNode>();
      check(stage1.document.toLatex()).equals(r'\frac{a}{b}');
      final stage2 = SmartInput.backspace(stage1);
      check(stage2.document.toLatex()).equals(r'\frac{}{b}');
    });
  });

  group('one classifier for typing and decode', () {
    test('typed symbols carry the same kind as decoded symbols', () {
      const cases = <(String, SymbolKind)>[
        (',', SymbolKind.punctuation),
        (r'\cdot', SymbolKind.operator),
        (r'\approx', SymbolKind.relation),
        (r'\in', SymbolKind.relation),
        ('!', SymbolKind.close),
        ('5', SymbolKind.number),
        ('+', SymbolKind.operator),
        ('=', SymbolKind.relation),
        ('a', SymbolKind.variable),
      ];
      for (final (value, expected) in cases) {
        final typed =
            EditorActions.insertSymbol(
                  _state(const <MathNode>[]),
                  value,
                ).document.root.children.single
                as SymbolNode;
        check(typed.kind, because: 'typed $value').equals(expected);
        final decoded = mathDocumentFromLatex(value).root.children.single;
        check(decoded, because: 'decoded $value').isA<SymbolNode>();
        check(
          (decoded as SymbolNode).kind,
          because: 'decoded $value',
        ).equals(expected);
      }
    });

    test(r'typed a\cdot b then / matches decoded behaviour', () {
      var typed = _state(const <MathNode>[]);
      for (final symbol in <String>['a', r'\cdot', 'b']) {
        typed = EditorActions.insertSymbol(typed, symbol);
      }
      final wrapped = SmartInput.wrapTermInFraction(typed);

      final decoded = EditorState(
        document: mathDocumentFromLatex(r'a\cdot b'),
        selection: MathSelection.collapsed(MathPosition(offset: 3)),
      );
      final decodedWrapped = SmartInput.wrapTermInFraction(decoded);

      check(wrapped.document.toLatex()).equals(r'a\cdot\frac{b}{}');
      check(
        wrapped.document.toLatex(),
      ).equals(decodedWrapped.document.toLatex());
    });

    test('NaN, Infinity and exponents are not typed numbers', () {
      for (final value in <String>['NaN', 'Infinity', '1e3', '-5']) {
        final node =
            EditorActions.insertSymbol(
                  _state(const <MathNode>[]),
                  value,
                ).document.root.children.single
                as SymbolNode;
        check(node.kind, because: value).equals(SymbolKind.variable);
      }
    });
  });

  group('leftovers', () {
    test('(a) unwrapping a TextNode keeps text-safe public LaTeX', () {
      final text = TextNode(id: 't', body: _textBody('a%'));
      final state = _state(<MathNode>[text], caret: 1);
      final stage1 = SmartInput.backspace(state);
      final stage2 = SmartInput.backspace(stage1);
      final latex = stage2.document.toLatex();
      // A bare `%` would comment out the rest of the public LaTeX.
      check(
        latex.contains('%') && !latex.contains(r'\%'),
        because: latex,
      ).isFalse;
      expect(
        () => mathDocumentFromLatex(latex),
        returnsNormally,
        reason: latex,
      );
    });

    test('(b) commitCommand places the caret in the first slot of '
        'every structure', () {
      const names = <String>[
        'sum',
        'int',
        'lim',
        'prod',
        'frac',
        'sqrt',
        'text',
      ];
      for (final name in names) {
        // Typing `\` is handled by command_mode in the real pipeline; call it
        // directly here so the repro is independent of the Flutter layer.
        var state = startCommand(_state(const <MathNode>[]), ids: _ids());
        state = appendToCommand(state, name);
        final committed = commitCommand(state, ids: _ids());
        final node = committed.document.root.children.single;
        check(node.slots, because: name).isNotEmpty;
        expect(committed.selection.extent.slotPath, <SlotSegment>[
          SlotSegment(node.id, 0),
        ], reason: 'commit \\$name');
      }
    });

    test('(b) custom structures also receive a first-slot caret', () {
      final matrix = MatrixNode(
        id: 'm',
        environment: 'pmatrix',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty],
        ],
      );
      final catalogue = CommandCatalogue.explicit(<CommandEntry>[
        CommandEntry(name: 'mymatrix', build: (_) => matrix),
      ]);
      var state = startCommand(_state(const <MathNode>[]), ids: _ids());
      state = appendToCommand(state, 'mymatrix');
      final committed = commitCommand(state, ids: _ids(), catalogue: catalogue);
      expect(committed.selection.extent.slotPath, <SlotSegment>[
        const SlotSegment('m', 0),
      ]);
    });
  });

  group('stale commitCommand doc comment', () {
    test('the doc comment no longer promises a top fuzzy match', () {
      final uri = Uri.parse(
        'package:math_editor_core/src/editing/'
        'command_mode.dart',
      );
      // Read the source through the test's own package resolution.
      final source = _readSource(uri);
      check(source.contains('top fuzzy match')).isFalse;
    });
  });
}

String _readSource(Uri uri) {
  // `dart:io` is fine in tests; the core *library* guard only scans `lib/`.
  final file = File(_sourcePath);
  return file.readAsStringSync();
}

const _sourcePath = 'lib/src/editing/command_mode.dart';
