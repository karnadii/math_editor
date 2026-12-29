import 'package:checks/checks.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

EditorState _letters(String text) {
  final ids = SequentialIdGenerator(start: 1);
  var state = EditorState(
    document: const MathDocument(),
    selection: MathSelection.collapsed(MathPosition(offset: 0)),
  );
  for (final rune in text.runes) {
    state = EditorActions.insertSymbol(
      state,
      String.fromCharCode(rune),
      ids: ids,
    );
  }
  return state;
}

EditorState _materialize(
  String text, {
  MathSymbolRegistry? registry,
  IdGenerator? ids,
}) => SmartInput.materializeTypedName(
  _letters(text),
  registry: registry,
  ids: ids ?? SequentialIdGenerator(start: 100),
);

SymbolNode _symbol(EditorState state) =>
    state.document.root.children.single as SymbolNode;

FunctionNode _function(EditorState state) =>
    state.document.root.children.single as FunctionNode;

void main() {
  group('typed functions', () {
    test('function names become one FunctionNode', () {
      for (final name in <String>[
        'sin',
        'cos',
        'tan',
        'arcsin',
        'log',
        'ln',
        'exp',
        'sinh',
      ]) {
        final state = _materialize(name);
        check(state.document.root.length, because: name).equals(1);
        check(_function(state).name, because: name).equals(name);
        check(state.selection.extent.offset, because: name).equals(1);
      }
    });

    test('sin does not become sinh and sinh stays whole', () {
      check(_function(_materialize('sin')).name).equals('sin');
      check(_function(_materialize('sinh')).name).equals('sinh');
      check(_function(_materialize('arcsin')).name).equals('arcsin');
    });

    test('letter traps resolve by a whole-run match', () {
      check(_symbol(_materialize('epsilon')).value).equals(r'\epsilon');
      check(_symbol(_materialize('psi')).value).equals(r'\psi');
      check(_symbol(_materialize('eta')).value).equals(r'\eta');
      check(_symbol(_materialize('theta')).value).equals(r'\theta');
      check(_function(_materialize('tan')).name).equals('tan');
      check(_function(_materialize('tanh')).name).equals('tanh');
    });
  });

  group('typed symbols and constants', () {
    test('Greek names and constants use their canonical identity', () {
      const expected = <String, String>{
        'pi': r'\pi',
        'alpha': r'\alpha',
        'beta': r'\beta',
        'theta': r'\theta',
        'epsilon': r'\epsilon',
        'psi': r'\psi',
        'infinity': r'\infty',
        'degree': r'\degree',
      };
      for (final entry in expected.entries) {
        final state = _materialize(entry.key);
        check(state.document.root.length, because: entry.key).equals(1);
        check(_symbol(state).value, because: entry.key).equals(entry.value);
        check(
          _symbol(state).kind,
          because: entry.key,
        ).equals(SymbolKind.variable);
      }
    });

    test('unknown and incomplete names stay literal letters', () {
      for (final name in <String>['notasymbol', 'si', 'epsi', 'th']) {
        final state = _materialize(name);
        check(state.document.root.length, because: name).equals(name.length);
        for (final child in state.document.root.children) {
          check(child, because: name).isA<SymbolNode>();
        }
      }
    });

    test('a run with a non-letter atom is not rewritten', () {
      final letters = _letters('sin');
      final state = SmartInput.materializeTypedName(
        EditorState(
          document: MathDocument(
            root: MathSlot(<MathNode>[
              ...letters.document.root.children,
              SymbolNode(id: 'open', value: '(', kind: SymbolKind.open),
            ]),
          ),
          selection: MathSelection.collapsed(MathPosition(offset: 4)),
        ),
      );
      check(state.document.root.length).equals(4);
    });
  });

  group('sqrt template and selection', () {
    test('sqrt becomes an empty radical with the caret inside', () {
      final state = _materialize('sqrt');
      check(state.document.root.length).equals(1);
      final node = state.document.root.children.single;
      check(node).isA<RadicalNode>();
      final radical = node as RadicalNode;
      check(radical.index).isNull;
      check(radical.radicand.isEmpty).isTrue;
      check(state.selection.isCollapsed).isTrue;
      check(state.selection.extent.offset).equals(0);
      check(state.selection.extent.slotPath.length).equals(1);
    });

    test('conversion keeps the surrounding content', () {
      final ids = SequentialIdGenerator(start: 50);
      var state = _letters('x');
      state = EditorActions.insertSymbol(state, '=', ids: ids);
      for (final letter in 'sin'.split('')) {
        state = EditorActions.insertSymbol(state, letter, ids: ids);
      }
      final converted = SmartInput.materializeTypedName(state, ids: ids);
      check(converted.document.root.children.length).equals(3);
      check(converted.document.root.children[0]).isA<SymbolNode>();
      check(converted.document.root.children[1]).isA<SymbolNode>();
      check(converted.document.root.children[2]).isA<FunctionNode>();
      check(
        (converted.document.root.children[2] as FunctionNode).name,
      ).equals('sin');
      check(converted.selection.extent.offset).equals(3);
    });
  });

  group('host extension and boundaries', () {
    test('a host can add a typed function or symbol', () {
      final registry = MathSymbolRegistry.standard.extend(
        <MathSymbolDefinition>[
          MathSymbolDefinition(
            canonicalLatex: r'\foo',
            kind: SymbolKind.variable,
            category: MathSymbolCategory.function,
            spokenKey: 'foo',
            typedNames: <String>['foo'],
          ),
          MathSymbolDefinition(
            canonicalLatex: r'\bar',
            kind: SymbolKind.variable,
            category: MathSymbolCategory.variable,
            spokenKey: 'bar',
            typedNames: <String>['bar'],
          ),
        ],
      );
      check(
        _function(_materialize('foo', registry: registry)).name,
      ).equals('foo');
      check(
        _symbol(_materialize('bar', registry: registry)).value,
      ).equals(r'\bar');
      check(_materialize('foo').document.root.length).equals(3);
    });

    test('only ASCII letters form a run', () {
      check(SmartInput.isTypedNameBoundary('a')).isFalse;
      check(SmartInput.isTypedNameBoundary('Z')).isFalse;
      check(SmartInput.isTypedNameBoundary('ab')).isFalse;
      for (final boundary in <String>[' ', '+', '(', '^', '_', ',', '2', '≤']) {
        check(
          SmartInput.isTypedNameBoundary(boundary),
          because: boundary,
        ).isTrue;
      }
    });

    test('a non-collapsed selection is unchanged', () {
      final letters = _letters('sin');
      final state = EditorState(
        document: letters.document,
        selection: MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 3),
        ),
      );
      check(SmartInput.materializeTypedName(state)).equals(state);
    });

    test('calculator names convert at a name boundary', () {
      for (final name in const <String>['floor', 'ceil', 'round', 'mod']) {
        final after = SmartInput.materializeTypedName(_letters(name));
        check(
          after.document.toLatex(),
          because: name,
        ).equals('\\operatorname{$name}');
      }
      for (final hostOnly in const <String>[
        'mean',
        'median',
        'stdev',
        'nCr',
        'nPr',
      ]) {
        final state = _letters(hostOnly);
        check(
          SmartInput.materializeTypedName(state),
          because: hostOnly,
        ).equals(state);
      }
    });
  });

  group('pointer boundary helper', () {
    MathSelection caret(int offset) =>
        MathSelection.collapsed(MathPosition(offset: offset));

    test('a tap inside or at the end of the run stays pending', () {
      final state = _letters('sin');
      for (final offset in <int>[1, 2, 3]) {
        check(
          SmartInput.isInsideTypedNameRun(state, caret(offset)),
          because: 'offset $offset',
        ).isTrue;
      }
    });

    test('a tap before the first letter leaves the run', () {
      check(SmartInput.isInsideTypedNameRun(_letters('sin'), caret(0))).isFalse;
    });

    test('an unknown run is not pending', () {
      check(SmartInput.isInsideTypedNameRun(_letters('xyz'), caret(1))).isFalse;
    });

    test('a drag selection is not a caret move', () {
      final state = _letters('sin');
      check(
        SmartInput.isInsideTypedNameRun(
          state,
          MathSelection(
            base: MathPosition(offset: 0),
            extent: MathPosition(offset: 1),
          ),
        ),
      ).isFalse;
    });
  });
}
