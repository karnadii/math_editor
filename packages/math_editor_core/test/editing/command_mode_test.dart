import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
import 'package:math_editor_core/src/katex_bridge/latex_codec.dart';
import 'package:test/test.dart';

EditorState _state(List<MathNode> nodes, int offset) => EditorState(
  document: MathDocument(root: MathSlot(nodes)),
  selection: MathSelection.collapsed(MathPosition(offset: offset)),
);

CommandBufferNode _buffer(String text) =>
    CommandBufferNode(id: 'b1', buffer: text);

void main() {
  group('CommandBufferNode', () {
    test('is a leaf with structural equality and id-ignoring equality', () {
      final a = CommandBufferNode(id: 'n1', buffer: 'alp');
      final same = CommandBufferNode(id: 'n1', buffer: 'alp');
      final otherId = CommandBufferNode(id: 'n2', buffer: 'alp');
      final otherText = CommandBufferNode(id: 'n1', buffer: 'beta');

      check(a.slots).isEmpty;
      check(a).equals(same);
      check(a.hashCode).equals(same.hashCode);
      check(a == otherId).isFalse;
      check(a == otherText).isFalse;
      check(a.equalsIgnoringIds(otherId)).isTrue;
      check(a.equalsIgnoringIds(otherText)).isFalse;
      check(() => a.withSlot(0, MathSlot.empty)).throws<RangeError>();
    });

    test('encodes to marker-free valid LaTeX and lowers as one token', () {
      final state = _state(<MathNode>[_buffer('alp')], 1);
      // An open buffer is published as valid LaTeX text.
      final encoded = state.document.toLatex();
      check(encoded == r'\alp').isFalse;
      check(encoded.contains('ZZMEB')).isFalse;
      final decoded = LatexCodec.decode(encoded);
      check(decoded.root.children.single).isA<TextNode>();

      // An incomplete command is not valid KaTeX, so lowering must not throw.
      final lowered = KatexLowering.lower(state.document);
      check(lowered.length).equals(1);

      final complete = _state(<MathNode>[_buffer('alpha')], 1);
      check(KatexLowering.lower(complete.document).length).equals(1);
    });
  });

  group('fuzzyRank', () {
    test('prefix outranks substring, which outranks subsequence', () {
      final ranked = fuzzyRank('alp', <String>[
        'xalpha',
        'alpha',
        'a_l_p',
        'beta',
      ]);
      check(ranked).deepEquals(<String>['alpha', 'xalpha', 'a_l_p']);
    });

    test('ties break on match position, length, then name', () {
      check(
        fuzzyRank('s', <String>['sum', 'sqrt', 'cos', 'sin']),
      ).deepEquals(<String>['sin', 'sum', 'sqrt', 'cos']);
      check(
        fuzzyRank('ra', <String>['sqrt', 'frac', 'gamma', 'alpha']),
      ).deepEquals(<String>['frac']);
    });

    test(
      'an empty query keeps candidate order and non-matches are dropped',
      () {
        check(
          fuzzyRank('', <String>['beta', 'alpha']),
        ).deepEquals(<String>['beta', 'alpha']);
        check(fuzzyRank('zzz', <String>['alpha', 'beta'])).isEmpty;
      },
    );
  });

  group('command lifecycle', () {
    test('start and append build the buffer at the caret', () {
      final ids = SequentialIdGenerator();
      var state = startCommand(
        _state(<MathNode>[
          SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
        ], 1),
        ids: ids,
      );
      check(findCommandBuffer(state)?.buffer).equals('');
      state = appendToCommand(state, 'a');
      state = appendToCommand(state, 'l');
      check(findCommandBuffer(state)?.buffer).equals('al');
      check(state.document.root.children.length).equals(2);
      check(state.selection.extent.offset).equals(2);
    });

    test('append outside a buffer leaves the document untouched', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
      ], 1);
      check(identical(appendToCommand(state, 'a'), state)).isTrue;
    });

    test('commit known commands as structured nodes', () {
      final ids = SequentialIdGenerator();
      final committed = commitCommand(
        _state(<MathNode>[_buffer('alpha')], 1),
        ids: ids,
      );
      final node = committed.document.root.children.single;
      check(node).equals(
        SymbolNode(id: 'n1', value: r'\alpha', kind: SymbolKind.variable),
      );
      check(committed.selection.extent.offset).equals(1);

      final frac = commitCommand(
        _state(<MathNode>[_buffer('frac')], 1),
        ids: ids,
      );
      final fraction = frac.document.root.children.single;
      check(
        fraction.equalsIgnoringIds(
          FractionNode(
            id: 'n2',
            numerator: MathSlot.empty,
            denominator: MathSlot.empty,
          ),
        ),
      ).isTrue;
      check(
        frac.selection.extent.slotPath,
      ).deepEquals(<SlotSegment>[SlotSegment('n2', 0)]);
    });

    test('a partial command commits raw LaTeX without a popover pick', () {
      final committed = commitCommand(
        _state(<MathNode>[_buffer('alp')], 1),
        ids: SequentialIdGenerator(),
      );
      // \alp is not an exact command, so no fuzzy match is committed.
      check(committed.document.root.children.single).isA<RawLatexNode>();
      check(
        (committed.document.root.children.single as RawLatexNode).latex,
      ).equals(r'\alp');
    });

    test('unknown commands commit as RawLatexNode', () {
      final committed = commitCommand(
        _state(<MathNode>[_buffer('zzz')], 1),
        ids: SequentialIdGenerator(),
      );
      final node = committed.document.root.children.single;
      check(node).equals(RawLatexNode(id: 'n1', latex: r'\zzz'));
      check(KatexLowering.lower(committed.document).length).equals(1);
    });

    test('backspace deletes one buffer character, then cancels', () {
      final ids = SequentialIdGenerator();
      var state = startCommand(_state(<MathNode>[], 0), ids: ids);
      for (final letter in 'alpha'.split('')) {
        state = appendToCommand(state, letter);
      }
      check(findCommandBuffer(state)?.buffer).equals('alpha');

      state = backspaceInCommand(state);
      check(findCommandBuffer(state)?.buffer).equals('alph');
      check(state.document.toLatex()).isNotEmpty;

      for (var i = 0; i < 4; i++) {
        state = backspaceInCommand(state);
      }
      check(findCommandBuffer(state)?.buffer).equals('');
      // An empty buffer is still open until the next Backspace cancels it.
      check(findCommandBuffer(state)).isNotNull;
      state = backspaceInCommand(state);
      check(findCommandBuffer(state)).isNull;
      check(state.document.root.children).isEmpty;
    });

    test('backspace outside a buffer is a no-op', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
      ], 1);
      check(identical(backspaceInCommand(state), state)).isTrue;
    });

    test(
      'a highlighted suggestion can be committed instead of the top match',
      () {
        final committed = commitCommand(
          _state(<MathNode>[_buffer('s')], 1),
          ids: SequentialIdGenerator(),
          selectedName: 'sin',
        );
        final node = committed.document.root.children.single;
        check(
          node.equalsIgnoringIds(FunctionNode(id: 'x', name: 'sin')),
        ).isTrue;
      },
    );

    test('a highlighted pick wins over an exact name', () {
      // `\in` is exact for buffer `in`, but an explicit popover pick of
      // `int` must commit the pick, not the exact name.
      final committed = commitCommand(
        _state(<MathNode>[_buffer('in')], 1),
        ids: SequentialIdGenerator(),
        selectedName: 'int',
      );
      final node = committed.document.root.children.single;
      check(node).isA<BigOpNode>();
      check((node as BigOpNode).operator).equals(r'\int');
    });

    test('an unknown pick falls back to the exact name', () {
      final committed = commitCommand(
        _state(<MathNode>[_buffer('alpha')], 1),
        ids: SequentialIdGenerator(),
        selectedName: 'noSuchCommand',
      );
      final node = committed.document.root.children.single;
      final decoded = LatexCodec.decode(r'\alpha').root.children.single;
      check(node.equalsIgnoringIds(decoded)).isTrue;
    });

    test('an unknown pick with no exact name commits raw LaTeX', () {
      final committed = commitCommand(
        _state(<MathNode>[_buffer('zzz')], 1),
        ids: SequentialIdGenerator(),
        selectedName: 'noSuchCommand',
      );
      final node = committed.document.root.children.single;
      check(node).isA<RawLatexNode>();
      check((node as RawLatexNode).latex).equals(r'\zzz');
    });

    test('cancel removes the buffer and restores the plain text', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
        _buffer('alp'),
      ], 2);
      final restored = cancelCommand(state);
      check(restored.document.root.children.length).equals(1);
      check(restored.document.toLatex()).equals('x');
      check(restored.selection.extent.offset).equals(1);
      check(findCommandBuffer(restored)).isNull;
    });

    test('commit and cancel are no-ops without an active buffer', () {
      final state = _state(<MathNode>[
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
      ], 1);
      check(identical(commitCommand(state), state)).isTrue;
      check(identical(cancelCommand(state), state)).isTrue;
    });
  });

  group('the whole catalogue', () {
    // The codec command table is the single source of truth. Adding a
    // command there without a matching catalogue entry fails this test.
    test('every structured codec command commits to the decoded node', () {
      for (final command in kStructuredLatexCommands) {
        final decodedDoc = LatexCodec.decode(command.decodeAs);
        check(decodedDoc.root.children.length, because: command.name).equals(1);
        final decoded = decodedDoc.root.children.single;
        // Committing a slotless big operator now opens its first
        // limit so the caret has somewhere to go. Decoding the bare command
        // still yields no limits; adjust only that expectation.
        final expected = decoded is BigOpNode && decoded.slots.isEmpty
            ? BigOpNode(
                id: decoded.id,
                operator: decoded.operator,
                lower: MathSlot.empty,
                upper: decoded.upper,
                limits: decoded.limits,
              )
            : decoded;
        check(expected is RawLatexNode, because: command.name).isFalse;
        check(
          defaultCommandCatalogue.find(command.name),
          because: command.name,
        ).isNotNull;

        final committed = commitCommand(
          _state(<MathNode>[_buffer(command.name)], 1),
          ids: SequentialIdGenerator(),
        );
        final actual = committed.document.root.children.single;
        check(
          actual.equalsIgnoringIds(expected),
          because: 'commit \\${command.name}',
        ).isTrue;
      }
    });

    test('table covers the required command families', () {
      final names = kStructuredLatexCommands.map((c) => c.name).toSet();
      for (final name in <String>[
        // lower- and uppercase Greek plus \var forms
        'alpha', 'omega', 'varepsilon', 'varphi', 'Gamma', 'Omega',
        'varGamma', 'varOmega',
        // operators, relations, arrows, misc symbols
        'pm', 'times', 'leq', 'in', 'to', 'Rightarrow', 'infty', 'eta', 'pi',
        // big operators
        'sum', 'prod', 'coprod', 'int', 'iint', 'iiint', 'oint', 'lim',
        // functions
        'sin', 'cos', 'det', 'log', 'ln', 'exp', 'max', 'min',
        // structural
        'frac', 'sqrt', 'text',
      ]) {
        check(names.contains(name), because: name).isTrue;
      }
    });

    test('matching is case-sensitive and an exact name always wins', () {
      final cases = <String, MathNode>{
        'in': SymbolNode(
          id: 'ignored',
          value: r'\in',
          kind: SymbolKind.relation,
        ),
        'eta': SymbolNode(
          id: 'ignored',
          value: r'\eta',
          kind: SymbolKind.variable,
        ),
        'Gamma': SymbolNode(
          id: 'ignored',
          value: r'\Gamma',
          kind: SymbolKind.variable,
        ),
        'Delta': SymbolNode(
          id: 'ignored',
          value: r'\Delta',
          kind: SymbolKind.variable,
        ),
        'pi': SymbolNode(
          id: 'ignored',
          value: r'\pi',
          kind: SymbolKind.variable,
        ),
      };
      for (final entry in cases.entries) {
        final committed = commitCommand(
          _state(<MathNode>[_buffer(entry.key)], 1),
          ids: SequentialIdGenerator(),
        );
        final actual = committed.document.root.children.single;
        check(
          actual.equalsIgnoringIds(entry.value),
          because: 'exact match for \\${entry.key}',
        ).isTrue;
      }

      // The exact name wins, so these must not degrade to a fuzzy neighbour.
      final inNode = commitCommand(
        _state(<MathNode>[_buffer('in')], 1),
        ids: SequentialIdGenerator(),
      ).document.root.children.single;
      check((inNode as SymbolNode).value).equals(r'\in');
      final eta = commitCommand(
        _state(<MathNode>[_buffer('eta')], 1),
        ids: SequentialIdGenerator(),
      ).document.root.children.single;
      check((eta as SymbolNode).value).equals(r'\eta');
      final gamma = commitCommand(
        _state(<MathNode>[_buffer('Gamma')], 1),
        ids: SequentialIdGenerator(),
      ).document.root.children.single;
      check((gamma as SymbolNode).value).equals(r'\Gamma');
    });

    test('an injected catalogue overrides the global default', () {
      final custom = CommandCatalogue.explicit(<CommandEntry>[
        CommandEntry(name: 'pm', build: (nodes) => nodes.symbol('CUSTOM')),
      ]);
      final committed = commitCommand(
        _state(<MathNode>[_buffer('pm')], 1),
        ids: SequentialIdGenerator(),
        catalogue: custom,
      );
      final node = committed.document.root.children.single;
      check((node as SymbolNode).value).equals('CUSTOM');
    });

    test('fuzzyRank is case-sensitive', () {
      check(
        fuzzyRank('G', <String>['gamma', 'Gamma']),
      ).deepEquals(<String>['Gamma']);
      check(fuzzyRank('P', <String>['pi', 'Pi'])).deepEquals(<String>['Pi']);
    });
  });
}
