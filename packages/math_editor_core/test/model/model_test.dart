import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathSlot _slot(String value) => MathSlot(<MathNode>[
  SymbolNode(id: 's$value', value: value, kind: SymbolKind.variable),
]);

MathSlot _mixedPrime(String id, String remainder) => MathSlot(<MathNode>[
  SymbolNode(id: '$id-prime', value: r'\prime', kind: SymbolKind.variable),
  ..._slot(remainder).children,
]);

void main() {
  group('ScriptNode.explicitBase is part of structural equality', () {
    test('equalsIgnoringIds distinguishes an explicit empty base', () {
      final implicit = ScriptNode(
        id: 'a',
        superscript: MathSlot.empty,
        explicitBase: false,
      );
      final explicit = ScriptNode(
        id: 'b',
        superscript: MathSlot.empty,
        explicitBase: true,
      );
      check(implicit.equalsIgnoringIds(explicit)).isFalse;
    });

    test('operator == distinguishes an explicit empty base', () {
      final implicit = ScriptNode(
        id: 'a',
        superscript: MathSlot.empty,
        explicitBase: false,
      );
      final explicit = ScriptNode(
        id: 'a',
        superscript: MathSlot.empty,
        explicitBase: true,
      );
      check(implicit == explicit).isFalse;
      check(implicit.hashCode == explicit.hashCode).isFalse;
    });
  });

  group('ScriptNode.explicitPrimeGroup is semantic metadata', () {
    test('equalsIgnoringIds distinguishes explicit and shorthand groups', () {
      final shorthand = ScriptNode(
        id: 'a',
        superscript: _mixedPrime('a', '2'),
        explicitPrimeGroup: false,
      );
      final explicit = ScriptNode(
        id: 'b',
        superscript: _mixedPrime('b', '2'),
        explicitPrimeGroup: true,
      );
      check(shorthand.equalsIgnoringIds(explicit)).isFalse;
    });

    test('operator == and hashCode include the source style', () {
      final shorthand = ScriptNode(
        id: 'a',
        superscript: _mixedPrime('a', '2'),
        explicitPrimeGroup: false,
      );
      final explicit = ScriptNode(
        id: 'a',
        superscript: _mixedPrime('b', '2'),
        explicitPrimeGroup: true,
      );
      check(shorthand == explicit).isFalse;
      check(shorthand.hashCode == explicit.hashCode).isFalse;
    });

    test('withSlot and normalized bases preserve the source style', () {
      final explicit = ScriptNode(
        id: 'p',
        superscript: _mixedPrime('a', '2'),
        explicitPrimeGroup: true,
      );
      final rebuilt = explicit.withSlot(0, _mixedPrime('b', '3')) as ScriptNode;
      check(rebuilt.explicitPrimeGroup).isTrue;
      final normalized =
          MathSlot(<MathNode>[
                explicit,
              ]).withNormalizedScriptBases().children.single
              as ScriptNode;
      check(normalized.explicitBase).isTrue;
      check(normalized.explicitPrimeGroup).isTrue;
    });

    test('the source style cannot outlive its mixed prime prefix', () {
      final explicit = ScriptNode(
        id: 'p',
        superscript: _mixedPrime('a', '2'),
        explicitPrimeGroup: true,
      );
      check(explicit.explicitPrimeGroup).isTrue;
      for (final slot in <MathSlot>[
        MathSlot.empty,
        _slot('2'),
        MathSlot(<MathNode>[
          SymbolNode(id: 'pp', value: r'\prime', kind: SymbolKind.variable),
        ]),
      ]) {
        final rebuilt = explicit.withSlot(0, slot) as ScriptNode;
        check(
          rebuilt.explicitPrimeGroup,
          because: slot.children.map((child) => child.runtimeType).join(','),
        ).isFalse;
      }
    });
  });

  group('MatrixNode rejects empty grids', () {
    test('rows: [] is rejected', () {
      expect(
        () => MatrixNode(
          id: 'm',
          environment: 'pmatrix',
          rows: <List<MathSlot>>[],
        ),
        throwsArgumentError,
      );
    });

    test('rows: [[]] is rejected', () {
      expect(
        () => MatrixNode(
          id: 'm',
          environment: 'pmatrix',
          rows: <List<MathSlot>>[<MathSlot>[]],
        ),
        throwsArgumentError,
      );
    });

    test('a normal grid is still accepted', () {
      final matrix = MatrixNode(
        id: 'm',
        environment: 'pmatrix',
        rows: <List<MathSlot>>[
          <MathSlot>[MathSlot.empty, _slot('b')],
          <MathSlot>[_slot('c')],
        ],
      );
      check(matrix.slots.length).equals(3);
      check(matrix.rows.length).equals(2);
    });
  });

  group('slots do not allocate per access', () {
    test('repeated .slots reads return the same list instance', () {
      final nodes = <MathNode>[
        FractionNode(
          id: 'f',
          numerator: MathSlot.empty,
          denominator: MathSlot.empty,
        ),
        RadicalNode(id: 'r', radicand: MathSlot.empty),
        ScriptNode(id: 's', superscript: MathSlot.empty),
        DelimiterNode(id: 'd', left: '(', right: ')', body: MathSlot.empty),
        BigOpNode(id: 'o', operator: r'\sum'),
        TextNode(id: 't', body: MathSlot.empty),
        MatrixNode(
          id: 'm',
          environment: 'pmatrix',
          rows: <List<MathSlot>>[
            <MathSlot>[MathSlot.empty],
          ],
        ),
      ];
      for (final node in nodes) {
        check(
          identical(node.slots, node.slots),
          because: '${node.runtimeType}.slots allocated twice',
        ).isTrue;
      }
    });
  });
}
