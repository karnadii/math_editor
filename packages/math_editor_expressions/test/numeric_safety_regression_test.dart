import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:math_expressions/math_expressions.dart';
import 'package:test/test.dart';

// Regression tests for the numeric safety,
// 19 and 25. Everything goes through evaluate()/tryEvaluate(), which is the
// scalar entry point hosts use; direct RealEvaluator use is only asserted
// where the built handlers themselves were fixed (hyperbolic functions and
// preserved vector building).

MathExportNode _node(
  String latex, {
  MathExportOptions options = const MathExportOptions(),
}) {
  final result = MathExportConverter(
    options: options,
  ).convertDocument(LatexCodec.decode(latex));
  check(result.errors, because: latex).isEmpty;
  return result.node!;
}

MathExpression _expr(String latex) =>
    (_node(latex) as ExpressionStatement).expression;

MathExpressionsResult _build(String latex) =>
    MathExpressionsAdapter().build(_node(latex));

MathExpressionsResult _buildExpr(
  String latex, {
  Map<String, double Function(List<double>)> hostFunctions =
      const <String, double Function(List<double>)>{},
  MathExportOptions options = const MathExportOptions(),
}) {
  final statement = _node(latex, options: options) as ExpressionStatement;
  return MathExpressionsAdapter(
    hostFunctions: hostFunctions,
  ).build(statement.expression);
}

num _evalDirect(Expression expression) =>
    RealEvaluator(ContextModel()).evaluate(expression);

MathExpressionsEvaluation _try(
  String latex, {
  Map<String, num> variables = const <String, num>{},
}) => _buildExpr(latex).tryEvaluate(variables: variables);

void _expectFailureAt(MathExpressionsEvaluation evaluation, String? nodeId) {
  check(evaluation.isSuccess).isFalse;
  check(evaluation.value).isNull;
  check(evaluation.errors).length.equals(1);
  check(
    evaluation.errors.single.code,
  ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
  check(evaluation.errorNodeIds).deepEquals(<String>{nodeId!});
}

void main() {
  group('6: factorial safety', () {
    test('fractional literal factorials fail at the factorial node', () {
      for (final latex in <String>['2.5!', '2.1!']) {
        final expression = _expr(latex);
        final evaluation = _buildExpr(latex).tryEvaluate();
        _expectFailureAt(evaluation, expression.nodeId);
      }
    });

    test('fractional, negative and huge variable factorials fail', () {
      for (final value in <num>[2.5, -1, 171, 1000000]) {
        final evaluation = _try('x!', variables: <String, num>{'x': value});
        check(evaluation.isSuccess, because: '$value').isFalse;
        check(
          evaluation.errors.single.code,
        ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
      }
    });

    test('huge literal factorials fail instead of looping to overflow', () {
      for (final latex in <String>['171!', '1000!']) {
        final evaluation = _try(latex);
        check(evaluation.isSuccess, because: latex).isFalse;
      }
    });

    test('valid factorials still evaluate, including 170!', () {
      check(_try('0!').value).equals(1.0);
      check(_try('5!').value).equals(120.0);
      final largest = _try('170!');
      check(largest.isSuccess).isTrue;
      check(largest.value! > 7.25e306 && largest.value! < 7.26e306).isTrue;
      check(
        _buildExpr('x!').evaluate(variables: <String, num>{'x': 5}),
      ).equals(120);
    });

    test('evaluate throws StateError for fractional and huge factorials', () {
      check(() => _buildExpr('2.5!').evaluate()).throws<StateError>();
      check(() => _buildExpr('171!').evaluate()).throws<StateError>();
      check(
        () => _buildExpr('x!').evaluate(variables: <String, num>{'x': 1000000}),
      ).throws<StateError>();
    });

    test('a parent power cannot hide a fractional factorial', () {
      final power = _expr('2.5!^0') as BinaryExpression;
      final factorial = power.left as FactorialExpression;
      _expectFailureAt(_try('2.5!^0'), factorial.nodeId);
    });

    test('a grouped repeated factorial applies twice', () {
      // `(3!)!` keeps its grouping: the inner factorial is inside the
      // group, so the outer `!` applies to 6. Adjacent `3!!` is the
      // double factorial instead (see the tests).
      check(_try('(3!)!').value).equals(720.0);
      check(_try('3!!').value).equals(3.0);
    });
  });

  group('7: invalid domains cannot report success', () {
    test('invalid logarithm bases fail at the log node', () {
      for (final latex in <String>[r'\log_0(9)', r'\log_1(9)']) {
        _expectFailureAt(_try(latex), _expr(latex).nodeId);
      }
      for (final base in <num>[0, -2]) {
        final evaluation = _try(
          r'\log_b(9)',
          variables: <String, num>{'b': base},
        );
        check(evaluation.isSuccess, because: '$base').isFalse;
      }
      final half = _try(r'\log_b(9)', variables: <String, num>{'b': 0.5});
      check(half.isSuccess).isTrue;
      check(
        half.value,
      ).isNotNull().isCloseTo(math.log(9) / math.log(0.5), 1e-12);
    });

    test('non-positive logarithm arguments fail', () {
      for (final latex in <String>[r'\log_2(0)', r'\log_2(-8)', r'\ln(0)']) {
        _expectFailureAt(_try(latex), _expr(latex).nodeId);
      }
    });

    test('division and modulo by zero fail at the operation node', () {
      final outer = _expr('1/(1/0)') as BinaryExpression;
      final inner = outer.right as BinaryExpression;
      _expectFailureAt(_try('1/(1/0)'), inner.nodeId);

      _expectFailureAt(_try(r'\frac{1}{0}'), _expr(r'\frac{1}{0}').nodeId);
      _expectFailureAt(
        _try(r'\operatorname{mod}(5,0)'),
        _expr(r'\operatorname{mod}(5,0)').nodeId,
      );
      check(() => _buildExpr('1/(1/0)').evaluate()).throws<StateError>();
    });

    test('a non-real intermediate cannot be hidden by sgn or a power', () {
      final sgn = _expr(r'\operatorname{sgn}(\sqrt{-1})') as FunctionExpression;
      final root = sgn.argument as RootExpression;
      _expectFailureAt(_try(r'\operatorname{sgn}(\sqrt{-1})'), root.nodeId);

      final power = _expr(r'\sqrt{-1}^0') as BinaryExpression;
      final sqrtNode = power.left as RootExpression;
      _expectFailureAt(_try(r'\sqrt{-1}^0'), sqrtNode.nodeId);
    });

    test('arcsin and arccos reject arguments outside [-1, 1]', () {
      for (final latex in <String>[r'\arcsin(2)', r'\arccos(-2)']) {
        _expectFailureAt(_try(latex), _expr(latex).nodeId);
      }
    });

    test('power domains: 0^0, negative powers of zero, fractional bases', () {
      final zeroZero = _try('0^x', variables: <String, num>{'x': 0});
      check(zeroZero.isSuccess).isFalse;
      final zeroNegative = _try('0^x', variables: <String, num>{'x': -1});
      check(zeroNegative.isSuccess).isFalse;

      final cube = _try(r'x^{\frac{1}{3}}', variables: <String, num>{'x': -8});
      check(cube.isSuccess).isTrue;
      check(cube.value).isNotNull().isCloseTo(-2, 1e-12);

      final unreduced = _try(
        r'x^{\frac{2}{6}}',
        variables: <String, num>{'x': -8},
      );
      check(unreduced.isSuccess).isTrue;
      check(unreduced.value).isNotNull().isCloseTo(-2, 1e-12);

      final power = _expr(r'x^{\frac{1}{2}}') as BinaryExpression;
      _expectFailureAt(
        _try(r'x^{\frac{1}{2}}', variables: <String, num>{'x': -8}),
        power.nodeId,
      );
      check(_try('x^2', variables: <String, num>{'x': -8}).value).equals(64.0);
      check(
        _try('x^3', variables: <String, num>{'x': -8}).value,
      ).equals(-512.0);
    });
  });

  group('8: indexed roots in the real domain', () {
    test('odd roots of negative radicands keep their sign', () {
      check(_try(r'\sqrt[3]{-8}').value).isNotNull().isCloseTo(-2, 1e-12);
      check(_buildExpr(r'\sqrt[3]{-8}').evaluate()).isCloseTo(-2, 1e-12);
      check(
        _try(r'\sqrt[3]{x}', variables: <String, num>{'x': -8}).value,
      ).isNotNull().isCloseTo(-2, 1e-12);
      check(
        _try(r'\sqrt[n]{-8}', variables: <String, num>{'n': 3}).value,
      ).isNotNull().isCloseTo(-2, 1e-12);
      check(
        _try(r'\sqrt[n]{-8}', variables: <String, num>{'n': -3}).value,
      ).isNotNull().isCloseTo(-0.5, 1e-12);
    });

    test('zero and even indices reject negative radicands at the root', () {
      _expectFailureAt(_try(r'\sqrt[0]{0.5}'), _expr(r'\sqrt[0]{0.5}').nodeId);
      _expectFailureAt(_try(r'\sqrt[2]{-4}'), _expr(r'\sqrt[2]{-4}').nodeId);
      final evaluation = _try(
        r'\sqrt[n]{-8}',
        variables: <String, num>{'n': 2},
      );
      check(evaluation.isSuccess).isFalse;
      check(() => _buildExpr(r'\sqrt[0]{0.5}').evaluate()).throws<StateError>();
    });

    test('square root of a negative fails at the root node', () {
      _expectFailureAt(_try(r'\sqrt{-1}'), _expr(r'\sqrt{-1}').nodeId);
    });

    test('positive indexed roots still work', () {
      check(_try(r'\sqrt[3]{27}').value).isNotNull().isCloseTo(3, 1e-12);
      check(
        _try(r'\sqrt[n]{27}', variables: <String, num>{'n': 3}).value,
      ).isNotNull().isCloseTo(3, 1e-12);
    });
  });

  group('17: hyperbolic stability', () {
    test('large tanh and coth saturate instead of overflowing', () {
      check(_try(r'\tanh(1000)').value).equals(1.0);
      check(_try(r'\tanh(-1000)').value).equals(-1.0);
      check(_try(r'\coth(-1000)').value).equals(-1.0);
      check(_try(r'\coth(1000)').value).equals(1.0);
      // The built handlers are fixed too, so direct evaluator use agrees.
      check(_evalDirect(_buildExpr(r'\tanh(1000)').expression!)).equals(1.0);
    });

    test('tiny sinh and tanh do not cancel to zero', () {
      check(
        _try(r'\sinh(0.00000000000000001)').value,
      ).isNotNull().isCloseTo(1e-17, 1e-18);
      check(
        _try(r'\tanh(0.00000000000000001)').value,
      ).isNotNull().isCloseTo(1e-17, 1e-18);
      check(
        _try(r'\sinh(0.001)').value,
      ).isNotNull().isCloseTo(0.001000000166666675, 1e-15);
    });

    test('moderate hyperbolic values match reference values', () {
      check(
        _try(r'\sinh(1)').value,
      ).isNotNull().isCloseTo(1.1752011936438014, 1e-12);
      check(
        _try(r'\cosh(1)').value,
      ).isNotNull().isCloseTo(1.5430806348152437, 1e-12);
      check(
        _try(r'\tanh(1)').value,
      ).isNotNull().isCloseTo(0.7615941559557649, 1e-12);
      check(
        _try(r'\coth(1)').value,
      ).isNotNull().isCloseTo(1.5430806348152437 / 1.1752011936438014, 1e-12);
    });

    test('sinh and cosh overflow honestly at 1000', () {
      for (final latex in <String>[r'\sinh(1000)', r'\cosh(1000)']) {
        _expectFailureAt(_try(latex), _expr(latex).nodeId);
      }
    });
  });

  group('18: trig poles', () {
    test('exact poles fail at the function node', () {
      for (final latex in <String>[
        r'\tan\left(\frac{\pi}{2}\right)',
        r'\sec\left(\frac{\pi}{2}\right)',
        r'\csc(\pi)',
        r'\cot(\pi)',
        r'\csc(0)',
        r'\tan\left(\frac{3\pi}{2}\right)',
      ]) {
        _expectFailureAt(_try(latex), _expr(latex).nodeId);
      }
      check(
        () => _buildExpr(r'\tan\left(\frac{\pi}{2}\right)').evaluate(),
      ).throws<StateError>();
    });

    test('nearby valid angles keep their large finite values', () {
      final tanValue = _try(r'\tan\left(\frac{\pi}{2}+0.001\right)');
      check(tanValue.isSuccess).isTrue;
      check(
        tanValue.value,
      ).isNotNull().isCloseTo(math.tan(math.pi / 2 + 0.001), 1e-6);

      final cscValue = _try(r'\csc\left(\pi+0.001\right)');
      check(cscValue.isSuccess).isTrue;
      check(
        cscValue.value,
      ).isNotNull().isCloseTo(1 / math.sin(math.pi + 0.001), 1e-6);

      final secValue = _try(r'\sec\left(\frac{\pi}{2}-0.001\right)');
      check(secValue.isSuccess).isTrue;
      check(
        secValue.value,
      ).isNotNull().isCloseTo(1 / math.cos(math.pi / 2 - 0.001), 1e-6);

      final veryNear = _try(r'\tan\left(\frac{\pi}{2}+0.000000001\right)');
      check(veryNear.isSuccess).isTrue;
      check(veryNear.value! < -9e8).isTrue;
    });

    test('tiny nonzero angles and large arguments are not poles', () {
      for (final x in [1e-17, 1e20]) {
        final variables = {'x': x};
        check(_try(r'\sin(x)', variables: variables).value).equals(math.sin(x));
        check(
          _try(r'\csc(x)', variables: variables).value,
        ).equals(1 / math.sin(x));
      }
    });

    test('exact zeros and reciprocal neighbours still evaluate', () {
      check(_try(r'\sin(\pi)').value).equals(0.0);
      check(_try(r'\cos\left(\frac{\pi}{2}\right)').value).equals(0.0);
      check(_try(r'\tan(\pi)').value).equals(0.0);
      check(_try(r'\sec(0)').value).equals(1.0);
      check(
        _try(r'\csc\left(\frac{\pi}{2}\right)').value,
      ).isNotNull().isCloseTo(1, 1e-9);
      check(
        _try(r'\cot\left(\frac{\pi}{2}\right)').value,
      ).isNotNull().isCloseTo(0, 1e-9);
    });
  });

  group('19: singleton lists do not leak through scalar evaluation', () {
    test('building a singleton list is preserved, scalar use is not', () {
      final statement = _node('[2]') as ListStatement;
      final result = _build('[2]');
      check(result.errors).isEmpty;
      final vector = result.expression! as Vector;
      check(vector.length).equals(1);
      check(_evalDirect(vector[0])).equals(2);

      _expectFailureAt(result.tryEvaluate(), statement.nodeId);
      check(() => result.evaluate()).throws<StateError>();
    });

    test('a singleton multiplied or called still fails at the vector', () {
      final sum = _expr('[2]+3') as BinaryExpression;
      final vector = sum.left as VectorExpression;
      _expectFailureAt(_try('[2]+3'), vector.nodeId);

      final sine = _expr(r'\sin([3])') as FunctionExpression;
      final argument = sine.argument as VectorExpression;
      _expectFailureAt(_try(r'\sin([3])'), argument.nodeId);

      final product = _try('2[3]');
      check(product.isSuccess).isFalse;
    });

    test('multi-element lists and points fail scalar evaluation too', () {
      final sum = _expr('[1,2]+3') as BinaryExpression;
      final vector = sum.left as VectorExpression;
      _expectFailureAt(_try('[1,2]+3'), vector.nodeId);

      final point = _node(r'\left(1,2\right)') as PointStatement;
      _expectFailureAt(_build(r'\left(1,2\right)').tryEvaluate(), point.nodeId);
    });

    test('variable provenance on a vector is preserved', () {
      final statement = _node('[x,2]') as ListStatement;
      final variable = statement.elements.first as VariableExpression;
      final result = _build('[x,2]');
      check(result.variables).deepEquals(<String>{'x'});
      check(
        result.nodeIdsForVariable('x'),
      ).deepEquals(<String>[variable.nodeId!]);
      final evaluation = result.tryEvaluate(variables: <String, num>{'x': 3});
      check(evaluation.isSuccess).isFalse;
      check(evaluation.errorNodeIds).deepEquals(<String>{statement.nodeId!});
    });
  });

  group('25: runtime errors name the offending node, callbacks run once', () {
    test('a throwing host function is reported at its node, once', () {
      var calls = 0;
      final result = _buildExpr(
        'f(1)',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (_) {
            calls += 1;
            throw StateError('boom');
          },
        },
      );
      final hostNode =
          (_node(
                    'f(1)',
                    options: const MathExportOptions(
                      knownFunctions: <String>{'f'},
                    ),
                  )
                  as ExpressionStatement)
              .expression;
      final evaluation = result.tryEvaluate();
      check(calls).equals(1);
      _expectFailureAt(evaluation, hostNode.nodeId);
      check(evaluation.errors.single.message.contains('boom')).isTrue;
      // evaluate() rethrows the host exception unchanged.
      check(() => result.evaluate()).throws<StateError>();
      check(calls).equals(2);
    });

    test('host callbacks run exactly once per occurrence', () {
      var calls = 0;
      final result = _buildExpr(
        'f(f(1))',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (args) {
            calls += 1;
            return args.single * 2;
          },
        },
      );
      final evaluation = result.tryEvaluate();
      check(evaluation.value).equals(4.0);
      check(calls).equals(2);
    });

    test('domain validation does not evaluate a host argument twice', () {
      var calls = 0;
      final result = _buildExpr(
        r'\log_0(f(1))',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (args) {
            calls += 1;
            return args.single;
          },
        },
      );
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(calls).equals(1);
    });

    test('a non-finite host result fails at the host node', () {
      var calls = 0;
      final result = _buildExpr(
        'f(1)',
        options: const MathExportOptions(knownFunctions: <String>{'f'}),
        hostFunctions: <String, double Function(List<double>)>{
          'f': (_) {
            calls += 1;
            return double.infinity;
          },
        },
      );
      final evaluation = result.tryEvaluate();
      check(calls).equals(1);
      check(evaluation.isSuccess).isFalse;
      check(evaluation.errorNodeIds).isNotEmpty;
      check(() => result.evaluate()).throws<StateError>();
    });

    test('overflow is attributed to the overflowing operation', () {
      _expectFailureAt(_try(r'\exp(1000)'), _expr(r'\exp(1000)').nodeId);
    });

    test('a JSON-decoded tree without ids still fails cleanly', () {
      final restored = MathExportJson.fromJson(
        MathExportJson.toJson(_expr(r'\log_0(9)')),
      );
      final result = MathExpressionsAdapter().build(restored);
      check(result.nodeIds).isEmpty;
      final evaluation = result.tryEvaluate();
      check(evaluation.isSuccess).isFalse;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
      check(evaluation.errorNodeIds).isEmpty;
    });
  });
}
