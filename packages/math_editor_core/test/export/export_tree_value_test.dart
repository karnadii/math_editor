import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:test/test.dart';

// The neutral export tree is public API. Its value semantics
// (`==`, `hashCode`, `toString`) and the complete MathJSON tag table are
// exercised directly, including every malformed JSON shape the decoder
// rejects.

/// Two separate-but-equal values must be `==` with the same hash, and a
/// different value must not be equal. Building the pairs without `const`
/// guarantees they are distinct instances, so equality is really exercised.
void _valueSemantics<T extends MathExportNode>(
  T first,
  T equalTwin,
  T different,
) {
  check(first == equalTwin).isTrue;
  check(first == different).isFalse;
  check(first.hashCode).equals(equalTwin.hashCode);
  check(first.toString()).isNotEmpty;
}

void main() {
  group('expression value semantics', () {
    test('number and variable compare fields, not identity', () {
      _valueSemantics(
        NumberExpression(2, source: '2', nodeId: 'a'),
        NumberExpression(2, source: '2', nodeId: 'a'),
        NumberExpression(3, source: '3', nodeId: 'c'),
      );
      _valueSemantics(
        VariableExpression('x', nodeId: 'a'),
        VariableExpression('x', nodeId: 'a'),
        VariableExpression('y', nodeId: 'c'),
      );
    });

    test('unary nodes compare their operand', () {
      _valueSemantics(
        NegateExpression(VariableExpression('x'), nodeId: 'a'),
        NegateExpression(VariableExpression('x'), nodeId: 'a'),
        NegateExpression(VariableExpression('y'), nodeId: 'c'),
      );
      _valueSemantics(
        FactorialExpression(VariableExpression('x'), nodeId: 'a'),
        FactorialExpression(VariableExpression('x'), nodeId: 'a'),
        FactorialExpression(VariableExpression('y'), nodeId: 'c'),
      );
    });

    test('binary nodes compare operator and operands', () {
      _valueSemantics(
        BinaryExpression(
          MathBinaryOperator.add,
          VariableExpression('x'),
          NumberExpression(1),
          nodeId: 'a',
        ),
        BinaryExpression(
          MathBinaryOperator.add,
          VariableExpression('x'),
          NumberExpression(1),
          nodeId: 'a',
        ),
        BinaryExpression(
          MathBinaryOperator.subtract,
          VariableExpression('x'),
          NumberExpression(1),
          nodeId: 'c',
        ),
      );
    });

    test('function and exponential nodes compare their argument', () {
      _valueSemantics(
        FunctionExpression(
          MathFunctionKind.sin,
          VariableExpression('x'),
          nodeId: 'a',
        ),
        FunctionExpression(
          MathFunctionKind.sin,
          VariableExpression('x'),
          nodeId: 'a',
        ),
        FunctionExpression(
          MathFunctionKind.cos,
          VariableExpression('x'),
          nodeId: 'c',
        ),
      );
      _valueSemantics(
        ExponentialExpression(VariableExpression('x'), nodeId: 'a'),
        ExponentialExpression(VariableExpression('x'), nodeId: 'a'),
        ExponentialExpression(VariableExpression('y'), nodeId: 'c'),
      );
    });

    test('log and root nodes compare every part', () {
      _valueSemantics(
        LogExpression(
          base: NumberExpression(2),
          argument: VariableExpression('x'),
          nodeId: 'a',
        ),
        LogExpression(
          base: NumberExpression(2),
          argument: VariableExpression('x'),
          nodeId: 'a',
        ),
        LogExpression(
          base: NumberExpression(10),
          argument: VariableExpression('x'),
          nodeId: 'c',
        ),
      );
      _valueSemantics(
        RootExpression(
          index: NumberExpression(3),
          radicand: VariableExpression('x'),
          nodeId: 'a',
        ),
        RootExpression(
          index: NumberExpression(3),
          radicand: VariableExpression('x'),
          nodeId: 'a',
        ),
        RootExpression(radicand: VariableExpression('x'), nodeId: 'c'),
      );
    });

    test('vector, point and subscript nodes compare list contents', () {
      _valueSemantics(
        VectorExpression(<MathExpression>[NumberExpression(1)], nodeId: 'a'),
        VectorExpression(<MathExpression>[NumberExpression(1)], nodeId: 'a'),
        VectorExpression(<MathExpression>[NumberExpression(2)], nodeId: 'c'),
      );
      _valueSemantics(
        PointExpression(<MathExpression>[
          NumberExpression(1),
          NumberExpression(2),
        ], nodeId: 'a'),
        PointExpression(<MathExpression>[
          NumberExpression(1),
          NumberExpression(2),
        ], nodeId: 'a'),
        PointExpression(<MathExpression>[
          NumberExpression(1),
          NumberExpression(3),
        ], nodeId: 'c'),
      );
      _valueSemantics(
        SubscriptExpression(
          VariableExpression('x'),
          NumberExpression(1),
          nodeId: 'a',
        ),
        SubscriptExpression(
          VariableExpression('x'),
          NumberExpression(1),
          nodeId: 'a',
        ),
        SubscriptExpression(
          VariableExpression('x'),
          NumberExpression(2),
          nodeId: 'c',
        ),
      );
    });

    test('sum and product compare variable, bounds and body', () {
      _valueSemantics(
        SumExpression(
          variable: 'i',
          body: VariableExpression('i'),
          lower: NumberExpression(1),
          upper: VariableExpression('n'),
          nodeId: 'a',
        ),
        SumExpression(
          variable: 'i',
          body: VariableExpression('i'),
          lower: NumberExpression(1),
          upper: VariableExpression('n'),
          nodeId: 'a',
        ),
        SumExpression(
          variable: 'j',
          body: VariableExpression('j'),
          nodeId: 'c',
        ),
      );
      _valueSemantics(
        ProductExpression(
          variable: 'i',
          body: VariableExpression('i'),
          lower: NumberExpression(1),
          upper: VariableExpression('n'),
          nodeId: 'a',
        ),
        ProductExpression(
          variable: 'i',
          body: VariableExpression('i'),
          lower: NumberExpression(1),
          upper: VariableExpression('n'),
          nodeId: 'a',
        ),
        ProductExpression(
          variable: 'j',
          body: VariableExpression('j'),
          nodeId: 'c',
        ),
      );
    });

    test('integral, limit and derivative compare every field', () {
      _valueSemantics(
        IntegralExpression(
          body: VariableExpression('x'),
          variable: 'x',
          lower: NumberExpression(0),
          upper: NumberExpression(1),
          nodeId: 'a',
        ),
        IntegralExpression(
          body: VariableExpression('x'),
          variable: 'x',
          lower: NumberExpression(0),
          upper: NumberExpression(1),
          nodeId: 'a',
        ),
        IntegralExpression(
          body: VariableExpression('x'),
          variable: 'x',
          nodeId: 'c',
        ),
      );
      _valueSemantics(
        LimitExpression(
          variable: 'x',
          target: NumberExpression(0),
          body: VariableExpression('x'),
          direction: MathLimitDirection.right,
          nodeId: 'a',
        ),
        LimitExpression(
          variable: 'x',
          target: NumberExpression(0),
          body: VariableExpression('x'),
          direction: MathLimitDirection.right,
          nodeId: 'a',
        ),
        LimitExpression(
          variable: 'x',
          target: NumberExpression(0),
          body: VariableExpression('x'),
          nodeId: 'c',
        ),
      );
      _valueSemantics(
        DerivativeExpression(
          variable: 'x',
          body: VariableExpression('x'),
          nodeId: 'a',
        ),
        DerivativeExpression(
          variable: 'x',
          body: VariableExpression('x'),
          nodeId: 'a',
        ),
        DerivativeExpression(
          variable: 'y',
          body: VariableExpression('y'),
          nodeId: 'c',
        ),
      );
    });

    test('host function calls compare name and argument list', () {
      _valueSemantics(
        HostFunctionExpression('f', <MathExpression>[
          VariableExpression('x'),
        ], nodeId: 'a'),
        HostFunctionExpression('f', <MathExpression>[
          VariableExpression('x'),
        ], nodeId: 'a'),
        HostFunctionExpression('g', <MathExpression>[
          VariableExpression('x'),
        ], nodeId: 'c'),
      );
    });
  });

  group('statement value semantics', () {
    test('expression statements wrap their expression', () {
      _valueSemantics(
        ExpressionStatement(VariableExpression('x'), nodeId: 'a'),
        ExpressionStatement(VariableExpression('x'), nodeId: 'a'),
        ExpressionStatement(VariableExpression('y'), nodeId: 'c'),
      );
    });

    test('relation statements compare operands and relations', () {
      _valueSemantics(
        RelationStatement(
          operands: <MathExpression>[
            VariableExpression('x'),
            NumberExpression(1),
          ],
          relations: <MathRelation>[MathRelation.equal],
          nodeId: 'a',
        ),
        RelationStatement(
          operands: <MathExpression>[
            VariableExpression('x'),
            NumberExpression(1),
          ],
          relations: <MathRelation>[MathRelation.equal],
          nodeId: 'a',
        ),
        RelationStatement(
          operands: <MathExpression>[
            VariableExpression('x'),
            NumberExpression(2),
          ],
          relations: <MathRelation>[MathRelation.equal],
          nodeId: 'c',
        ),
      );
    });

    test('function definitions compare name, parameters and body', () {
      _valueSemantics(
        FunctionDefinitionStatement(
          name: 'f',
          parameters: <String>['x'],
          body: VariableExpression('x'),
          nodeId: 'a',
        ),
        FunctionDefinitionStatement(
          name: 'f',
          parameters: <String>['x'],
          body: VariableExpression('x'),
          nodeId: 'a',
        ),
        FunctionDefinitionStatement(
          name: 'g',
          parameters: <String>['x'],
          body: VariableExpression('x'),
          nodeId: 'c',
        ),
      );
    });

    test('point and list statements compare their elements', () {
      _valueSemantics(
        PointStatement(<MathExpression>[
          NumberExpression(1),
          NumberExpression(2),
        ], nodeId: 'a'),
        PointStatement(<MathExpression>[
          NumberExpression(1),
          NumberExpression(2),
        ], nodeId: 'a'),
        PointStatement(<MathExpression>[
          NumberExpression(1),
          NumberExpression(3),
        ], nodeId: 'c'),
      );
      _valueSemantics(
        ListStatement(<MathExpression>[NumberExpression(1)], nodeId: 'a'),
        ListStatement(<MathExpression>[NumberExpression(1)], nodeId: 'a'),
        ListStatement(<MathExpression>[NumberExpression(2)], nodeId: 'c'),
      );
    });

    test('piecewise branches and statements compare their branches', () {
      final branch = MathPiecewiseBranch(value: VariableExpression('x'));
      final twin = MathPiecewiseBranch(value: VariableExpression('x'));
      final conditional = MathPiecewiseBranch(
        value: VariableExpression('x'),
        condition: RelationStatement(
          operands: <MathExpression>[
            VariableExpression('x'),
            NumberExpression(0),
          ],
          relations: <MathRelation>[MathRelation.greaterThan],
        ),
      );
      check(branch == twin).isTrue;
      check(branch == conditional).isFalse;
      check(branch.hashCode).equals(twin.hashCode);
      check(branch.toString()).contains('MathPiecewiseBranch');
      _valueSemantics(
        PiecewiseStatement(<MathPiecewiseBranch>[
          MathPiecewiseBranch(value: VariableExpression('x')),
        ], nodeId: 'a'),
        PiecewiseStatement(<MathPiecewiseBranch>[
          MathPiecewiseBranch(value: VariableExpression('x')),
        ], nodeId: 'a'),
        PiecewiseStatement(<MathPiecewiseBranch>[
          MathPiecewiseBranch(value: VariableExpression('y')),
        ], nodeId: 'c'),
      );
    });

    test('invalid relation and piecewise shapes are rejected up front', () {
      check(
        () => RelationStatement(
          operands: <MathExpression>[NumberExpression(1)],
          relations: <MathRelation>[MathRelation.equal],
        ),
      ).throws<ArgumentError>();
      check(
        () => RelationStatement(
          operands: <MathExpression>[NumberExpression(1)],
          relations: const <MathRelation>[],
        ),
      ).throws<ArgumentError>();
      check(
        () => PiecewiseStatement(const <MathPiecewiseBranch>[]),
      ).throws<ArgumentError>();
    });
  });

  group('relation identities', () {
    test('aliases resolve to their canonical relation', () {
      check(MathRelation.fromLatex('=')).equals(MathRelation.equal);
      check(MathRelation.fromLatex(r'\neq')).equals(MathRelation.notEqual);
      check(
        MathRelation.fromLatex(r'\leq'),
      ).equals(MathRelation.lessThanOrEqual);
      check(
        MathRelation.fromLatex(r'\geq'),
      ).equals(MathRelation.greaterThanOrEqual);
      check(
        MathRelation.fromLatex(r'\approx'),
      ).equals(MathRelation.approximately);
      check(MathRelation.fromLatex('∼')).equals(MathRelation.similar);
      check(MathRelation.fromLatex('≡')).equals(MathRelation.equivalent);
      check(
        MathRelation.fromLatex(r'\propto'),
      ).equals(MathRelation.proportional);
    });

    test('unknown relations keep their spelling and have no operation', () {
      final membership = MathRelation.fromLatex(r'\in');
      check(membership.kind).equals(MathRelationKind.other);
      check(membership.latex).equals(r'\in');
      check(membership.jsonOperation).isNull;
      check(MathRelation.proportional.jsonOperation).equals('Proportional');
      check(MathRelation.approaches.jsonOperation).equals('Approaches');
      check(MathRelation.equivalent.jsonOperation).equals('Equivalent');
    });

    test('relations compare spelling and kind', () {
      final first = MathRelation.fromLatex(r'\le');
      final second = MathRelation.fromLatex(r'\leq');
      check(first == second).isTrue;
      check(first.hashCode).equals(second.hashCode);
      check(first.toString()).contains(r'\le');
      check(first == MathRelation.lessThan).isFalse;
    });
  });

  group('MathJSON tag table', () {
    const expressionCases = <Object?>[
      <Object?>['Negate', 1],
      <Object?>['Add', 1, 2],
      <Object?>['Subtract', 1, 2],
      <Object?>['Multiply', 1, 2],
      <Object?>['Divide', 1, 2],
      <Object?>['Modulo', 1, 2],
      <Object?>['Power', 1, 2],
      <Object?>['Factorial', 3],
      <Object?>['Sin', 'x'],
      <Object?>['Cos', 'x'],
      <Object?>['Tan', 'x'],
      <Object?>['Asin', 'x'],
      <Object?>['Acos', 'x'],
      <Object?>['Atan', 'x'],
      <Object?>['Abs', 'x'],
      <Object?>['Ceil', 'x'],
      <Object?>['Floor', 'x'],
      <Object?>['Round', 'x'],
      <Object?>['Sgn', 'x'],
      <Object?>['Ln', 'x'],
      <Object?>['Sec', 'x'],
      <Object?>['Csc', 'x'],
      <Object?>['Cot', 'x'],
      <Object?>['Sinh', 'x'],
      <Object?>['Cosh', 'x'],
      <Object?>['Tanh', 'x'],
      <Object?>['Coth', 'x'],
      <Object?>['Exp', 'x'],
      <Object?>['Log', 2, 'x'],
      <Object?>['Sqrt', 'x'],
      <Object?>['Root', 3, 'x'],
      <Object?>['Vector', 1, 2],
      <Object?>['Subscript', 'x', 1],
      <Object?>['Sum', 'i', 'i', 1, 'n'],
      <Object?>['Product', 'i', 'i', 1, 'n'],
      <Object?>['Integral', 'x', 'x', 0, 1],
      <Object?>['Limit', 'x', 'x', 0, 'left'],
      <Object?>['Derivative', 'x', 'x'],
      <Object?>['Call', 'f', 'x', 1],
    ];

    test('every expression tag decodes and re-encodes unchanged', () {
      for (final json in expressionCases) {
        final decoded = MathExportJson.fromJson(json);
        check(decoded, because: '$json').isA<MathExpression>();
        check(
          MathExportJson.toJson(decoded) as List<Object?>,
          because: '$json',
        ).deepEquals(json as List<Object?>);
      }
    });

    test('every statement tag decodes and re-encodes unchanged', () {
      const statementCases = <Object?>[
        <Object?>['Expression', 'x'],
        <Object?>['Equal', 'x', 1],
        <Object?>['NotEqual', 'x', 1],
        <Object?>['Less', 'x', 1],
        <Object?>['LessEqual', 'x', 1],
        <Object?>['Greater', 'x', 1],
        <Object?>['GreaterEqual', 'x', 1],
        <Object?>['Approximate', 'x', 1],
        <Object?>['Similar', 'x', 1],
        <Object?>['Equivalent', 'x', 1],
        <Object?>['Approaches', 'x', 1],
        <Object?>['Proportional', 'x', 1],
        <Object?>['Relation', r'\in', 'x', 'S'],
        <Object?>[
          'RelationChain',
          <Object?>['=', '<'],
          <Object?>['a', 'b', 'c'],
        ],
        <Object?>[
          'Function',
          'f',
          <Object?>['x'],
          <Object?>['Add', 'x', 1],
        ],
        <Object?>['Point', 1, 2],
        <Object?>['List', 1, 2],
        <Object?>[
          'Piecewise',
          <Object?>[
            'Branch',
            'x',
            <Object?>['Greater', 'x', 0],
          ],
          <Object?>['Branch', 0, null],
        ],
      ];
      for (final json in statementCases) {
        final decoded = MathExportJson.fromJson(json);
        check(decoded, because: '$json').isA<MathStatement>();
        check(
          MathExportJson.toJson(decoded) as List<Object?>,
          because: '$json',
        ).deepEquals(json as List<Object?>);
      }
    });

    test('malformed JSON shapes are rejected with FormatException', () {
      const malformed = <Object?>[
        <Object?>[],
        <Object?>[1, 2],
        <Object?>['Bogus'],
        <Object?>['Add'],
        <Object?>[
          'Add',
          1,
          <Object?>['Expression', 1],
        ],
        <Object?>[
          'RelationChain',
          '=',
          <Object?>[1, 2],
        ],
        <Object?>['Limit', 1, 'x', 0, 'sideways'],
        <Object?>[
          'Function',
          'f',
          <Object?>[1],
          2,
        ],
        <Object?>['Piecewise'],
        <Object?>[
          'Piecewise',
          <Object?>['NotBranch', 1, null],
        ],
        <Object?>[
          'Piecewise',
          <Object?>[
            'Branch',
            1,
            <Object?>['Add', 1, 2],
          ],
        ],
      ];
      for (final json in malformed) {
        check(
          () => MathExportJson.fromJson(json),
          because: '$json',
        ).throws<FormatException>();
      }
    });
  });
}
