import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:math_expressions/math_expressions.dart';
import 'package:test/test.dart';

// Build math_expressions objects straight from the neutral tree and
// evaluate the same corpus shapes the converter produces.

MathExportNode _node(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
}) {
  final result = MathExportConverter(
    options: options,
  ).convertDocument(LatexCodec.decode(latex));
  check(result.errors).isEmpty;
  return result.node!;
}

MathExpressionsResult _build(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
  Map<String, double Function(List<double>)> hostFunctions = const {},
}) {
  return MathExpressionsAdapter(
    hostFunctions: hostFunctions,
  ).build(_node(latex, options: options));
}

num _eval(Expression expression, {Map<String, num> variables = const {}}) {
  final context = ContextModel();
  for (final entry in variables.entries) {
    context.bindVariableName(entry.key, Number(entry.value));
  }
  return RealEvaluator(context).evaluate(expression);
}

void main() {
  group('arithmetic and algebra', () {
    test('evaluates a linear expression', () {
      final result = _build('2x+1');
      check(result.errors).isEmpty;
      check(_eval(result.expression!, variables: {'x': 3})).equals(7);
    });

    test('evaluates implicit products and points', () {
      final result = _build('x(x+1)');
      check(_eval(result.expression!, variables: {'x': 2})).equals(6);

      final point = _build(r'\left(3,4\right)');
      final vector = point.expression! as Vector;
      check(vector.length).equals(2);
      check(_eval(vector[0])).equals(3);
      check(_eval(vector[1])).equals(4);
    });

    test('evaluates powers, roots, abs, rounding and factorial', () {
      check(_eval(_build('2^{10}').expression!)).equals(1024);
      check(_eval(_build(r'\sqrt{9}').expression!)).equals(3);
      check(_eval(_build(r'\sqrt[3]{8}').expression!)).equals(2);
      check(_eval(_build(r'\left|-3\right|').expression!)).equals(3);
      check(_eval(_build(r'\lceil 1.2\rceil').expression!)).equals(2);
      check(_eval(_build(r'\lfloor 1.8\rfloor').expression!)).equals(1);
      check(_eval(_build(r'\operatorname{sgn}(-2)').expression!)).equals(-1);
      check(_eval(_build(r'\operatorname{round}(1.5)').expression!)).equals(2);
      check(
        _eval(_build(r'\operatorname{round}(-1.5)').expression!),
      ).equals(-2);
      check(_eval(_build('5!').expression!)).equals(120);
    });
  });

  group('functions', () {
    test('evaluates trigonometric functions and their arguments', () {
      check(
        _eval(_build(r'\sin\left(\pi/2\right)').expression!),
      ).isCloseTo(1, 1e-9);
      check(
        _eval(_build(r'\sin^2\left(\pi/2\right)').expression!),
      ).isCloseTo(1, 1e-9);
      check(
        _eval(_build(r'\sin x^2').expression!, variables: {'x': 2}),
      ).isCloseTo(math.sin(4), 1e-9);
      check(_eval(_build(r'\cos(0)').expression!)).isCloseTo(1, 1e-9);
      check(_eval(_build(r'\tan(0)').expression!)).isCloseTo(0, 1e-9);
      check(
        _eval(_build(r'\arcsin(1)').expression!),
      ).isCloseTo(math.pi / 2, 1e-9);
    });

    test('evaluates logarithms and the exponential', () {
      check(_eval(_build(r'\log_2(8)').expression!)).isCloseTo(3, 1e-9);
      check(_eval(_build(r'\log(100)').expression!)).isCloseTo(2, 1e-9);
      check(_eval(_build(r'\ln\left(e\right)').expression!)).isCloseTo(1, 1e-9);
      check(_eval(_build(r'\exp(0)').expression!)).isCloseTo(1, 1e-9);
    });

    test('numeric functions the library lacks become AlgorithmicFunctions', () {
      check(_eval(_build(r'\sec(0)').expression!)).isCloseTo(1, 1e-9);
      check(
        _eval(_build(r'\csc\left(\pi/2\right)').expression!),
      ).isCloseTo(1, 1e-9);
      check(
        _eval(_build(r'\cot\left(\pi/4\right)').expression!),
      ).isCloseTo(1, 1e-9);
      check(_eval(_build(r'\sinh(0)').expression!)).isCloseTo(0, 1e-9);
      check(_eval(_build(r'\cosh(0)').expression!)).isCloseTo(1, 1e-9);
      check(_eval(_build(r'\tanh(0)').expression!)).isCloseTo(0, 1e-9);
      final e = math.exp(1);
      check(
        _eval(_build(r'\coth(1)').expression!),
      ).isCloseTo((e + 1 / e) / (e - 1 / e), 1e-9);
    });

    test('a host function needs a handler and uses it', () {
      final missing = _build(
        'f(3)',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
      );
      check(missing.expression).isNull;
      check(
        missing.errors.single.code,
      ).equals(MathExpressionsErrorCode.unknownHostFunction);
      check(missing.errors.single.nodeId).isNotNull;

      final result = _build(
        'f(3)',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (args) => args.single * 2,
        },
      );
      check(result.errors).isEmpty;
      check(_eval(result.expression!)).equals(6);
    });

    test('a declared calculator name uses its host handler', () {
      final result = _build(
        r'\operatorname{mean}(2,4)',
        options: const MathExportOptions(knownFunctions: <String>{'mean'}),
        hostFunctions: <String, double Function(List<double>)>{
          'mean': (args) => (args[0] + args[1]) / 2,
        },
      );
      check(result.errors).isEmpty;
      check(_eval(result.expression!)).equals(3);
    });
  });

  group('evaluation helper', () {
    test('evaluates with explicit variable bindings', () {
      final result = _build('2x+1');
      check(result.evaluate(variables: {'x': 3})).equals(7);
    });

    test('maps an unbound variable name to its node id', () {
      final result = _build('2x+1');
      final statement = _node('2x+1') as ExpressionStatement;
      final variable = (statement.expression as BinaryExpression).left;
      final product = variable as BinaryExpression;
      check(result.nodeIdForVariable('x')).equals(product.right.nodeId);
      check(result.nodeIdForVariable('missing')).isNull;
    });

    test('reports a missing expression', () {
      final result = _build(r'\sum_{i=1}^{n} i');
      check(() => result.evaluate()).throws<StateError>();
    });
  });

  group('node mapping and derivation', () {
    test('every built expression maps back to its source node id', () {
      final statement = _node('x+1') as ExpressionStatement;
      final node = statement.expression;
      final result = MathExpressionsAdapter().build(node);
      check(result.errors).isEmpty;
      check(result.nodeIds).isNotEmpty;
      final topId = node.nodeId;
      check(result.nodeIds.containsValue(topId)).isTrue;
      final variable = (node as BinaryExpression).left;
      check(result.nodeIds.containsValue(variable.nodeId)).isTrue;
    });

    test('nested values all map back to their neutral node ids', () {
      final statement = _node(r'x^2+\sin\left(y\right)') as ExpressionStatement;
      final result = MathExpressionsAdapter().build(statement.expression);
      final sum = statement.expression as BinaryExpression;
      final power = sum.left as BinaryExpression;
      final sine = sum.right as FunctionExpression;
      check(result.nodeIds.containsValue(sum.nodeId)).isTrue;
      check(result.nodeIds.containsValue(power.left.nodeId)).isTrue;
      check(result.nodeIds.containsValue(power.right.nodeId)).isTrue;
      check(result.nodeIds.containsValue(sine.argument.nodeId)).isTrue;
    });

    test('derive works on a built tree', () {
      final result = _build(r'x^3+\sin\left(x\right)');
      final derivative = result.expression!.derive('x');
      check(
        _eval(derivative, variables: {'x': 1}),
      ).isCloseTo(3 + math.cos(1), 1e-9);
    });

    test('a JSON round trip still builds and evaluates', () {
      final node = _node('2x+1');
      final restored = MathExportJson.fromJson(MathExportJson.toJson(node));
      final result = MathExpressionsAdapter().build(restored);
      check(_eval(result.expression!, variables: {'x': 4})).equals(9);
      check(result.nodeIds).isEmpty;
      // Variable discovery does not depend on node ids, so it still works on
      // a JSON-decoded tree even though positions are unavailable.
      check(result.variables).deepEquals(<String>{'x'});
      check(result.nodeIdsForVariable('x')).isEmpty;
    });
  });

  group('positioned errors', () {
    test('CAS-only expressions report their node id', () {
      for (final latex in <String>[
        r'\sum_{i=1}^{n} i^2',
        r'\int_0^1 x^2 dx',
        r'\lim_{x \to 0} \frac{\sin x}{x}',
        r'\frac{d}{dx} x^2',
        'x_i',
      ]) {
        final result = _build(latex);
        check(result.expression, because: latex).isNull;
        check(
          result.errors.single.code,
          because: latex,
        ).equals(MathExpressionsErrorCode.needsCas);
        check(result.errors.single.nodeId, because: latex).isNotNull;
      }
    });

    test('a non-expression statement is reported', () {
      final result = _build('y=x^2');
      check(result.expression).isNull;
      check(
        result.errors.single.code,
      ).equals(MathExpressionsErrorCode.unsupportedStatement);
    });
  });

  group('variables and positions', () {
    test('variables lists every referenced name once', () {
      final result = _build('x + y + x');
      check(result.variables).deepEquals(<String>{'x', 'y'});
    });

    test('adapter constants are values, not variables', () {
      final result = _build(r'\pi + x');
      check(result.variables).deepEquals(<String>{'x'});
    });

    test('nodeIdsForVariable reports every occurrence in document order', () {
      final statement = _node('x + x^2') as ExpressionStatement;
      final sum = statement.expression as BinaryExpression;
      final power = sum.right as BinaryExpression;
      final result = MathExpressionsAdapter().build(sum);
      check(result.errors).isEmpty;
      check(
        result.nodeIdsForVariable('x'),
      ).deepEquals(<String>[sum.left.nodeId!, power.left.nodeId!]);
      check(result.nodeIdsForVariable('missing')).isEmpty;
    });

    test('nodeIdForVariable keeps returning the first occurrence', () {
      final statement = _node('x + x^2') as ExpressionStatement;
      final sum = statement.expression as BinaryExpression;
      final result = MathExpressionsAdapter().build(sum);
      check(result.nodeIdForVariable('x')).equals(sum.left.nodeId);
      check(result.nodeIdForVariable('missing')).isNull;
    });

    test('unboundVariables diffs the bound names in document order', () {
      final result = _build('x + y + z');
      check(
        result.unboundVariables(<String>{'x', 'z'}),
      ).deepEquals(<String>{'y'});
      check(
        result.unboundVariables(const <String>{}),
      ).deepEquals(<String>{'x', 'y', 'z'});
    });

    test('exposed collections are unmodifiable', () {
      final result = _build('x + x');
      check(() => result.variables.add('y')).throws<UnsupportedError>();
      check(
        () => result.nodeIdsForVariable('x').add('id'),
      ).throws<UnsupportedError>();
      check(
        () => result.unboundVariables(const <String>{}).add('y'),
      ).throws<UnsupportedError>();
    });
  });

  group('tryEvaluate', () {
    test('returns the scalar value when every variable is bound', () {
      final evaluation = _build(
        '2x+1',
      ).tryEvaluate(variables: <String, num>{'x': 3});
      check(evaluation.isSuccess).isTrue;
      check(evaluation.value).equals(7.0);
      check(evaluation.errors).isEmpty;
      check(evaluation.errorNodeIds).isEmpty;
    });

    test('returns a typed error for one unbound variable', () {
      final statement = _node('2x+1') as ExpressionStatement;
      final result = MathExpressionsAdapter().build(statement.expression);
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(evaluation.value).isNull;
      check(evaluation.errors).length.equals(1);
      final error = evaluation.errors.single;
      check(
        error.code,
      ).equals(MathExpressionsEvaluationErrorCode.unboundVariable);
      check(error.message).equals('Variable not bound: x');
      check(error.nodeIds).deepEquals(result.nodeIdsForVariable('x'));
    });

    test('reports every node of a repeated unbound variable', () {
      final statement = _node('x + x^2') as ExpressionStatement;
      final sum = statement.expression as BinaryExpression;
      final power = sum.right as BinaryExpression;
      final result = MathExpressionsAdapter().build(sum);
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      final error = evaluation.errors.single;
      check(
        error.nodeIds,
      ).deepEquals(<String>[sum.left.nodeId!, power.left.nodeId!]);
      check(
        evaluation.errorNodeIds,
      ).deepEquals(<String>{sum.left.nodeId!, power.left.nodeId!});
    });

    test('reports each unbound variable with all of its nodes', () {
      final statement = _node('x + y + x') as ExpressionStatement;
      final result = MathExpressionsAdapter().build(statement.expression);
      final evaluation = result.tryEvaluate();
      check(evaluation.errors).length.equals(2);
      check(
        evaluation.errors.map((error) => error.message),
      ).deepEquals(<String>['Variable not bound: x', 'Variable not bound: y']);
      check(
        evaluation.errors.first.nodeIds,
      ).deepEquals(result.nodeIdsForVariable('x'));
      check(
        evaluation.errors.last.nodeIds,
      ).deepEquals(result.nodeIdsForVariable('y'));
      check(
        evaluation.errorNodeIds.length,
      ).equals(result.nodeIdsForVariable('x').length + 1);
    });

    test('only reports the variables that are still unbound', () {
      final evaluation = _build(
        'x + y',
      ).tryEvaluate(variables: <String, num>{'x': 1});
      check(evaluation.isSuccess).isFalse;
      check(evaluation.errors).length.equals(1);
      check(evaluation.errors.single.message).equals('Variable not bound: y');
    });

    test('returns existing build errors instead of evaluating', () {
      final result = _build(r'\sum_{i=1}^{n} i');
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(evaluation.errors).length.equals(result.errors.length);
      final error = evaluation.errors.single;
      check(
        error.code,
      ).equals(MathExpressionsEvaluationErrorCode.conversionFailed);
      check(error.message).equals(result.errors.single.message);
      check(error.nodeIds).deepEquals(<String>[result.errors.single.nodeId!]);
    });

    test('reports a result with no expression', () {
      final evaluation = MathExpressionsResult().tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(evaluation.value).isNull;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.noExpression);
    });

    test('turns a non-finite result into a typed error', () {
      final evaluation = _build(r'\frac{1}{0}').tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(evaluation.value).isNull;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
    });

    test('turns a non-scalar result into a typed error', () {
      final evaluation = _build(r'\left(1,2\right)').tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
    });

    test('turns a throwing host function into a typed error', () {
      final result = _build(
        'f(1)',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (_) => throw StateError('boom'),
        },
      );
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
    });
  });

  group('multi-child error collection', () {
    test('a point collects every failing coordinate', () {
      final point = PointExpression(<MathExpression>[
        const SumExpression(
          variable: 'i',
          body: NumberExpression(1),
          nodeId: 'sum',
        ),
        const IntegralExpression(body: NumberExpression(1), nodeId: 'integral'),
      ], nodeId: 'point');
      final result = MathExpressionsAdapter().build(point);
      check(result.expression).isNull;
      check(
        result.errors.map((error) => error.nodeId),
      ).deepEquals(<String?>['sum', 'integral']);
      check(result.errors.map((error) => error.code)).deepEquals(
        <MathExpressionsErrorCode>[
          MathExpressionsErrorCode.needsCas,
          MathExpressionsErrorCode.needsCas,
        ],
      );
    });

    test('a binary expression collects both operand failures', () {
      final binary = BinaryExpression(
        MathBinaryOperator.add,
        const SumExpression(
          variable: 'i',
          body: NumberExpression(1),
          nodeId: 'sum',
        ),
        const IntegralExpression(body: NumberExpression(1), nodeId: 'integral'),
        nodeId: 'add',
      );
      final result = MathExpressionsAdapter().build(binary);
      check(result.expression).isNull;
      check(
        result.errors.map((error) => error.nodeId),
      ).deepEquals(<String?>['sum', 'integral']);
    });

    test('a vector collects every failing element', () {
      final vector = VectorExpression(<MathExpression>[
        const LimitExpression(
          variable: 'x',
          target: NumberExpression(0),
          body: NumberExpression(1),
          nodeId: 'limit',
        ),
        const DerivativeExpression(
          variable: 'x',
          body: NumberExpression(1),
          nodeId: 'derivative',
        ),
      ], nodeId: 'vector');
      final result = MathExpressionsAdapter().build(vector);
      check(result.expression).isNull;
      check(
        result.errors.map((error) => error.nodeId),
      ).deepEquals(<String?>['limit', 'derivative']);
    });
  });
}
