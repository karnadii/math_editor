import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathExportResult _export(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
}) {
  return MathExportConverter(
    options: options,
  ).convertDocument(LatexCodec.decode(latex));
}

MathExportResult _exportExpression(String latex) {
  return _export(
    latex,
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  );
}

MathExpression _expression(String latex) {
  final result = _exportExpression(latex);
  check(result.errors, because: latex).isEmpty;
  return result.node! as MathExpression;
}

T _as<T extends MathExportNode>(Object? node) {
  check(node).isA<T>();
  return node as T;
}

MathDocument _decode(String latex) => LatexCodec.decode(latex);

void main() {
  group('item 5: malformed big-operator bounds are rejected', () {
    test('a scripted sum or product variable is not a plain variable', () {
      for (final latex in <String>[
        r'\sum_{i^2=1}^3 i',
        r'\sum_{i_k=1}^3 i',
        r'\sum_{i^2}^3 i',
        r'\prod_{k^2=0}^n k',
      ]) {
        final document = _decode(latex);
        final bigOp = document.root.children.first as BigOpNode;
        final result = MathExportConverter(
          options: const MathExportOptions(
            entryPoint: MathExportEntryPoint.expression,
          ),
        ).convertDocument(document);
        check(result.node, because: latex).isNull;
        check(result.errors, because: latex).length.equals(1);
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.malformedBounds);
        check(result.errors.single.nodeId, because: latex).equals(bigOp.id);
      }
    });

    test('a scripted limit variable is not a plain variable', () {
      for (final latex in <String>[r'\lim_{x^2\to4} x', r'\lim_{x_k\to0} x']) {
        final document = _decode(latex);
        final bigOp = document.root.children.first as BigOpNode;
        final result = MathExportConverter(
          options: const MathExportOptions(
            entryPoint: MathExportEntryPoint.expression,
          ),
        ).convertDocument(document);
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.malformedBounds);
        check(result.errors.single.nodeId, because: latex).equals(bigOp.id);
      }
    });

    test('a limit upper slot is rejected instead of dropped', () {
      final document = _decode(r'\lim_{x\to0}^2 x');
      final bigOp = document.root.children.first as BigOpNode;
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.malformedBounds);
      check(result.errors.single.nodeId).equals(bigOp.id);
    });

    test('valid bounds and one-sided target scripts are preserved', () {
      final sum = _as<SumExpression>(_expression(r'\sum_{i=1}^n i'));
      check(sum.variable).equals('i');
      check(_as<NumberExpression>(sum.lower!).value).equals(1);
      check(_as<VariableExpression>(sum.upper!).name).equals('n');

      final right = _as<LimitExpression>(_expression(r'\lim_{x\to0^+} x'));
      check(right.direction).equals(MathLimitDirection.right);
      check(_as<NumberExpression>(right.target).value).equals(0);

      final left = _as<LimitExpression>(_expression(r'\lim_{x\to0^-} x'));
      check(left.direction).equals(MathLimitDirection.left);

      final squared = _as<LimitExpression>(_expression(r'\lim_{x\to0^2} x'));
      check(squared.direction).equals(MathLimitDirection.both);
      final target = _as<BinaryExpression>(squared.target);
      check(target.operator).equals(MathBinaryOperator.power);
    });
  });

  group('item 9: mismatched fences are rejected', () {
    test('half-open intervals do not become points or lists', () {
      for (final latex in <String>[r'\left(0,1\right]', r'\left[0,1\right)']) {
        final document = _decode(latex);
        final delimiter = document.root.children.first as DelimiterNode;
        final result = MathExportConverter().convertDocument(document);
        check(result.node, because: latex).isNull;
        check(result.errors, because: latex).length.equals(1);
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.unmatchedDelimiter);
        check(result.errors.single.nodeId, because: latex).equals(delimiter.id);
      }
    });

    test('a mismatched call fence is not a call group', () {
      final document = _decode(r'\sin\left(0\right]');
      final delimiter = document.root.children
          .whereType<DelimiterNode>()
          .single;
      final result = MathExportConverter().convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unmatchedDelimiter);
      check(result.errors.single.nodeId).equals(delimiter.id);

      final known = _export(
        r'f\left(x\right]',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
      );
      check(known.node).isNull;
      check(
        known.errors.single.code,
      ).equals(MathExportErrorCode.unmatchedDelimiter);
    });

    test('a nested mismatched fence is rejected', () {
      final result = _export(r'\left(\left[0,1\right)\right)');
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unmatchedDelimiter);
    });

    test('matched fences keep their existing meanings', () {
      final point = _export(r'\left(0,1\right)');
      check(_as<PointStatement>(point.node).coordinates).length.equals(2);

      final list = _export(r'\left[0,1\right]');
      check(_as<ListStatement>(list.node).elements).length.equals(2);

      final sin = _as<FunctionExpression>(
        _as<ExpressionStatement>(
          _export(r'\sin\left(0\right)').node,
        ).expression,
      );
      check(sin.function).equals(MathFunctionKind.sin);
    });
  });

  group('item 10: JSON import requires exact arity', () {
    test('extra operands are rejected, never dropped', () {
      final malformed = <Object?>[
        <Object?>['Negate', 1, 2],
        <Object?>['Add', 1, 2, 3],
        <Object?>['Subtract', 1, 2, 3],
        <Object?>['Multiply', 1, 2, 3],
        <Object?>['Divide', 1, 2, 3],
        <Object?>['Modulo', 1, 2, 3],
        <Object?>['Power', 2, 3, 4],
        <Object?>['Factorial', 3, 2],
        <Object?>['Sin', 0, 1],
        <Object?>['Cos', 0, 1],
        <Object?>['Exp', 1, 2],
        <Object?>['Log', 2, 8, 9],
        <Object?>['Sqrt', 9, 2],
        <Object?>['Root', 3, 8, 9],
        <Object?>['Subscript', 'x', 1, 2],
        <Object?>['Derivative', 'x', 'x', 'x'],
        <Object?>['Expression', 'x', 'y'],
        <Object?>['Equal', 1, 2, 3],
        <Object?>['Less', 1, 2, 3],
        <Object?>['Approaches', 'x', 0, 0],
        <Object?>['Relation', r'\in', 'x', 'S', 'T'],
        <Object?>[
          'RelationChain',
          <Object?>['='],
          <Object?>[1, 2],
          <Object?>[3],
        ],
        <Object?>[
          'Function',
          'f',
          <Object?>['x'],
          'x',
          'y',
        ],
        <Object?>['Sum', 'i', 'i', 1, 'n', 'extra'],
        <Object?>['Product', 'i', 'i', 1, 'n', 'extra'],
        <Object?>['Integral', 'x', 'x', 0, 1, 'extra'],
        <Object?>['Limit', 'x', 'x', 0, 'both', 'extra'],
        <Object?>[
          'Add',
          <Object?>['Add', 1, 2, 3],
          4,
        ],
      ];
      for (final json in malformed) {
        check(
          () => MathExportJson.fromJson(json),
          because: '$json',
        ).throws<FormatException>();
      }
    });

    test('missing operands are still rejected', () {
      for (final json in <Object?>[
        <Object?>['Add', 1],
        <Object?>['Sin'],
        <Object?>['Equal', 1],
        <Object?>['Log', 2],
        <Object?>['Sum', 'i'],
        <Object?>['Limit', 'x', 'x'],
        <Object?>['Call'],
      ]) {
        check(
          () => MathExportJson.fromJson(json),
          because: '$json',
        ).throws<FormatException>();
      }
    });

    test('truncated optional tails and variadic tags are preserved', () {
      final sum = _as<SumExpression>(
        MathExportJson.fromJson(<Object?>['Sum', 'i', 'i']),
      );
      check(sum.variable).equals('i');
      check(sum.lower).isNull;
      check(sum.upper).isNull;

      final integral = _as<IntegralExpression>(
        MathExportJson.fromJson(<Object?>['Integral', 'x']),
      );
      check(integral.variable).isNull;

      final limit = _as<LimitExpression>(
        MathExportJson.fromJson(<Object?>['Limit', 'x', 'x', 0]),
      );
      check(limit.direction).equals(MathLimitDirection.both);

      check(
        MathExportJson.fromJson(<Object?>['Vector']),
      ).isA<VectorExpression>();
      final call = _as<HostFunctionExpression>(
        MathExportJson.fromJson(<Object?>['Call', 'f']),
      );
      check(call.arguments).isEmpty;
      check(MathExportJson.fromJson(<Object?>['List', 1])).isA<ListStatement>();
    });
  });

  group('item 12: a lone superscript circle is a degree conversion', () {
    test(r'`90^{\circ}` equals infix `90\degree`', () {
      final circle = _as<BinaryExpression>(_expression(r'90^{\circ}'));
      check(circle.operator).equals(MathBinaryOperator.multiply);
      check(_as<NumberExpression>(circle.left).value).equals(90);
      check(_as<VariableExpression>(circle.right).name).equals('degree');

      final infix = _expression(r'90\degree');
      check(circle.equalsIgnoringIds(infix)).isTrue;
    });

    test(r'`\sin(90^\circ)` composes inside the call', () {
      for (final latex in <String>[r'\sin(90^\circ)', r'\sin(90^{\circ})']) {
        final sin = _as<FunctionExpression>(_expression(latex));
        check(sin.function, because: latex).equals(MathFunctionKind.sin);
        final argument = _as<BinaryExpression>(sin.argument);
        check(
          argument.operator,
          because: latex,
        ).equals(MathBinaryOperator.multiply);
        check(_as<VariableExpression>(argument.right).name).equals('degree');
      }
      final infixSin = _expression(r'\sin(90\degree)');
      check(
        _expression(r'\sin(90^{\circ})').equalsIgnoringIds(infixSin),
      ).isTrue;
    });

    test('infix composition around a degree is preserved', () {
      final add = _as<BinaryExpression>(_expression(r'90^{\circ}+1'));
      check(add.operator).equals(MathBinaryOperator.add);
      check(_as<BinaryExpression>(add.left).right).isA<VariableExpression>();

      final product = _as<BinaryExpression>(_expression(r'90^{\circ}x'));
      check(product.operator).equals(MathBinaryOperator.multiply);
      check(
        _as<BinaryExpression>(product.left).operator,
      ).equals(MathBinaryOperator.multiply);

      final grouped = _as<BinaryExpression>(_expression(r'(30+60)^{\circ}'));
      check(grouped.operator).equals(MathBinaryOperator.multiply);
      check(
        _as<BinaryExpression>(grouped.left).operator,
      ).equals(MathBinaryOperator.add);

      final subscripted = _as<BinaryExpression>(_expression(r'x_i^{\circ}'));
      check(subscripted.operator).equals(MathBinaryOperator.multiply);
      check(
        _as<SubscriptExpression>(subscripted.left).base,
      ).isA<VariableExpression>();
      check(_as<VariableExpression>(subscripted.right).name).equals('degree');
    });

    test('a composition operator alone cannot supply a numeric operand', () {
      for (final latex in [r'x^{\circ+1}', r'x^{2\circ}']) {
        final result = _exportExpression(latex);
        check(result.node).isNull;
        check(result.errors.single.nodeId).isNotNull();
      }
    });

    test('unparenthesised function arguments stop at the next function or '
        'parenthesised group', () {
      final cases = <String, String>{
        r'\sin x\cos x': r'\sin(x)\cdot\cos(x)',
        r'\cos x\cos y': r'\cos(x)\cdot\cos(y)',
        r'\ln x\ln y': r'\ln(x)\cdot\ln(y)',
        r'\sin^2 x\cos^2 x': r'\sin^2(x)\cdot\cos^2(x)',
        r'\sin x(x+1)': r'\sin(x)\cdot(x+1)',
        r'\sin x\left(x+1\right)': r'\sin(x)\cdot(x+1)',
        r'\sin -x\cos x': r'\sin(-x)\cdot\cos(x)',
        r'\sin 2x\cos 3x': r'\sin(2x)\cdot\cos(3x)',
      };
      for (final entry in cases.entries) {
        final actual = _expression(entry.key);
        final expected = _expression(entry.value);
        check(
          actual.equalsIgnoringIds(expected),
          because: '${entry.key} -> ${MathExportJson.toJson(actual)}',
        ).isTrue;
      }
      // Nested prefix functions without an intervening operand still compose.
      check(
        _expression(
          r'\sin\cos x',
        ).equalsIgnoringIds(_expression(r'\sin(\cos x)')),
      ).isTrue;
    });
  });

  group('item 22: piecewise errors name the flattened cell', () {
    test('a missing second-row value reports slot 2', () {
      final document = _decode(r'\begin{cases}x&x>0\\&x<0\end{cases}');
      final matrix = document.root.children.single as MatrixNode;
      check(matrix.slots).length.equals(4);
      final result = MathExportConverter().convertDocument(document);
      check(result.node).isNull;
      check(result.errors.single.code).equals(MathExportErrorCode.emptySlot);
      check(result.errors.single.slotIndex).equals(2);
      check(result.errors.single.slotOwnerId).equals(matrix.id);
      check(result.errors.single.nodeId).equals(matrix.id);
    });

    test('a missing first-row value still reports slot 0', () {
      final result = _export(r'\begin{cases}&x>0\\2&x<0\end{cases}');
      check(result.node).isNull;
      check(result.errors.single.slotIndex).equals(0);
    });

    test('a scripted otherwise is rejected, not made unconditional', () {
      final document = _decode(
        r'\begin{cases}x&x>0\\2&\text{otherwise}^2\end{cases}',
      );
      final matrix = document.root.children.single as MatrixNode;
      final script = matrix.rows[1][1].children.last as ScriptNode;
      final result = MathExportConverter().convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.unsupportedConstruct);
      check(result.errors.single.nodeId).equals(script.id);

      final plain = _as<PiecewiseStatement>(
        _export(r'\begin{cases}x&x>0\\2&\text{otherwise}\end{cases}').node,
      );
      check(plain.branches).length.equals(2);
      check(plain.branches[1].condition).isNull;
    });
  });

  group('item 23: oversized numbers are rejected', () {
    test('a 320-digit integer is a malformed number, not Infinity', () {
      final latex = '9' * 320;
      final document = _decode(latex);
      final result = MathExportConverter(
        options: const MathExportOptions(
          entryPoint: MathExportEntryPoint.expression,
        ),
      ).convertDocument(document);
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.malformedNumber);
      check(
        result.errors.single.nodeId,
      ).equals(document.root.children.first.id);
    });

    test('integers past the exact int range are rejected', () {
      for (final latex in <String>[
        '9223372036854775809',
        '9223372036854775808',
        '99999999999999999999',
      ]) {
        final result = _exportExpression(latex);
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.malformedNumber);
      }
    });

    test('dotted literals past the safe integer range are rejected', () {
      for (final latex in <String>[
        '9223372036854775809.0',
        '12345678901234567890.5',
      ]) {
        final result = _exportExpression(latex);
        check(result.node, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExportErrorCode.malformedNumber);
      }
    });

    test('a nonzero literal that underflows to zero is rejected', () {
      final result = _exportExpression('0.${'0' * 400}1');
      check(result.node).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExportErrorCode.malformedNumber);
    });

    test('ordinary literals keep their values and source', () {
      final padded = _as<NumberExpression>(_expression('012.00'));
      check(padded.value).equals(12.0);
      check(padded.value).isA<double>();
      check(padded.source).equals('012.00');

      check(_as<NumberExpression>(_expression('5.')).value).equals(5.0);
      check(_as<NumberExpression>(_expression('.5')).value).equals(0.5);
      check(_as<NumberExpression>(_expression('0.0000001')).value).equals(1e-7);

      final safe = _as<NumberExpression>(_expression('9007199254740991'));
      check(safe.value).equals(9007199254740991);
      check(safe.value).isA<int>();
      check(jsonEncode(safe.toJson())).equals('9007199254740991');
    });

    test('non-finite JSON numbers are rejected at any depth', () {
      check(
        () => MathExportJson.fromJson(double.infinity),
      ).throws<FormatException>();
      check(
        () => MathExportJson.fromJson(double.nan),
      ).throws<FormatException>();
      check(
        () => MathExportJson.fromJson(<Object?>['Add', double.infinity, 1]),
      ).throws<FormatException>();
      check(MathExportJson.fromJson(1.5)).isA<NumberExpression>();
    });
  });

  group('item 24: a converter snapshots its name sets', () {
    test('mutating the source set cannot change an existing converter', () {
      final names = <String>{};
      final converter = MathExportConverter(
        options: MathExportOptions(knownFunctions: names),
      );
      final document = _decode('f(x)');

      final before = converter.convertDocument(document);
      final beforeCall = _as<BinaryExpression>(
        _as<ExpressionStatement>(before.node).expression,
      );
      check(beforeCall.operator).equals(MathBinaryOperator.multiply);

      names.add('f');
      final after = converter.convertDocument(document);
      check(after.node!.equalsIgnoringIds(before.node!)).isTrue;

      // A new converter snapshots the mutated set afresh.
      final rebuilt = MathExportConverter(
        options: MathExportOptions(knownFunctions: names),
      ).convertDocument(document);
      check(
        _as<ExpressionStatement>(rebuilt.node).expression,
      ).isA<HostFunctionExpression>();
    });

    test('user function names are snapshotted too', () {
      final names = <String>{};
      final converter = MathExportConverter(
        options: MathExportOptions(userFunctionNames: names),
      );
      final document = _decode('f(x)=x');
      final before = converter.convertDocument(document);
      check(before.node).isA<RelationStatement>();

      names.add('f');
      final after = converter.convertDocument(document);
      check(after.node!.equalsIgnoringIds(before.node!)).isTrue;
    });

    test('copyWith snapshots the sets it returns', () {
      final names = <String>{};
      const options = MathExportOptions();
      final copy = options.copyWith(
        knownFunctions: names,
        entryPoint: MathExportEntryPoint.expression,
      );
      names.add('f');
      check(copy.knownFunctions).isEmpty;
      check(() => copy.knownFunctions.add('g')).throws<UnsupportedError>();

      final result = _export('f(x)', options: copy);
      check(
        _as<BinaryExpression>(result.node).operator,
      ).equals(MathBinaryOperator.multiply);
    });

    test('the const options constructor remains available', () {
      const options = MathExportOptions(knownFunctions: <String>{'f'});
      check(options.knownFunctions.toList()).deepEquals(<String>['f']);
    });
  });
}
