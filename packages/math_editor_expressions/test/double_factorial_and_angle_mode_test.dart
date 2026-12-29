import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:test/test.dart';

// Scalar evaluation of the double factorial node, including its
// domain and overflow rules. Host-selected radians/degrees for
// circular trig, inverse results in the selected unit, exact poles in
// both modes, explicit degrees converted exactly once, and hyperbolic
// functions untouched by the mode.

MathExportNode _node(String latex) {
  final result = MathExportConverter().convertDocument(
    LatexCodec.decode(latex),
  );
  check(result.errors, because: latex).isEmpty;
  return result.node!;
}

MathExpression _expr(String latex) =>
    (_node(latex) as ExpressionStatement).expression;

MathExpressionsResult _build(
  String latex, {
  MathAngleMode angleMode = MathAngleMode.radians,
}) => MathExpressionsAdapter(angleMode: angleMode).build(_node(latex));

MathExpressionsResult _buildExpr(
  String latex, {
  MathAngleMode angleMode = MathAngleMode.radians,
}) {
  final statement = _node(latex) as ExpressionStatement;
  return MathExpressionsAdapter(
    angleMode: angleMode,
  ).build(statement.expression);
}

MathExpressionsEvaluation _try(
  String latex, {
  MathAngleMode angleMode = MathAngleMode.radians,
  Map<String, num> variables = const <String, num>{},
}) => _buildExpr(latex, angleMode: angleMode).tryEvaluate(variables: variables);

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
  group('double factorial evaluation', () {
    test('adjacent `!!` multiplies down by two', () {
      check(_try('0!!').value).equals(1.0);
      check(_try('1!!').value).equals(1.0);
      check(_try('3!!').value).equals(3.0);
      check(_try('4!!').value).equals(8.0);
      check(_try('5!!').value).equals(15.0);
      check(_try('6!!').value).equals(48.0);
      check(_try('x!!', variables: <String, num>{'x': 5}).value).equals(15.0);
    });

    test('a grouped `(3!)!` still applies the factorial twice', () {
      check(_try('(3!)!').value).equals(720.0);
      check(_try('(5!!)!').value).equals(1307674368000.0);
    });

    test('fractional and negative operands fail at the node', () {
      final node = _expr('2.5!!');
      check(node).isA<DoubleFactorialExpression>();
      _expectFailureAt(_try('2.5!!'), node.nodeId);

      for (final value in <num>[2.5, -3]) {
        final evaluation = _try('x!!', variables: <String, num>{'x': value});
        check(evaluation.isSuccess, because: '$value').isFalse;
        check(
          evaluation.errors.single.code,
        ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
      }
      check(() => _buildExpr('2.5!!').evaluate()).throws<StateError>();
    });

    test('overflowing operands fail instead of looping to infinity', () {
      final evaluation = _try('1000!!');
      check(evaluation.isSuccess).isFalse;
      check(
        evaluation.errors.single.code,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
      check(() => _buildExpr('1000!!').evaluate()).throws<StateError>();
    });

    test('a JSON round trip keeps the double factorial', () {
      final restored = MathExportJson.fromJson(
        MathExportJson.toJson(_expr('3!!')),
      );
      check(restored.equalsIgnoringIds(_expr('3!!'))).isTrue;
      final result = MathExpressionsAdapter().build(restored);
      check(result.tryEvaluate().value).equals(3.0);
    });
  });

  group('angle mode', () {
    test('radians stays the default and is unchanged', () {
      check(_try(r'\sin(90)').value).isNotNull().isCloseTo(math.sin(90), 1e-12);
      check(
        _try(r'\arcsin(1)').value,
      ).isNotNull().isCloseTo(math.pi / 2, 1e-12);
      check(_try(r'\sin(90\degree)').value).isNotNull().isCloseTo(1, 1e-12);
    });

    test('degrees reads circular arguments as degrees', () {
      MathExpressionsEvaluation degrees(String latex) =>
          _try(latex, angleMode: MathAngleMode.degrees);
      check(degrees(r'\sin(90)').value).isNotNull().isCloseTo(1, 1e-12);
      check(degrees(r'\cos(180)').value).isNotNull().isCloseTo(-1, 1e-12);
      check(degrees(r'\tan(45)').value).isNotNull().isCloseTo(1, 1e-12);
      check(degrees(r'\sec(60)').value).isNotNull().isCloseTo(2, 1e-9);
      check(degrees(r'\csc(30)').value).isNotNull().isCloseTo(2, 1e-9);
      check(degrees(r'\cot(45)').value).isNotNull().isCloseTo(1, 1e-9);
      check(
        _try(
          r'\sin(x)',
          angleMode: MathAngleMode.degrees,
          variables: <String, num>{'x': 90},
        ).value,
      ).isNotNull().isCloseTo(1, 1e-12);
    });

    test('degrees reports inverse results in degrees', () {
      MathExpressionsEvaluation degrees(String latex) =>
          _try(latex, angleMode: MathAngleMode.degrees);
      check(degrees(r'\arcsin(1)').value).isNotNull().isCloseTo(90, 1e-9);
      check(degrees(r'\arccos(0)').value).isNotNull().isCloseTo(90, 1e-9);
      check(degrees(r'\arctan(1)').value).isNotNull().isCloseTo(45, 1e-9);
      check(degrees(r'\arcsin(0.5)').value).isNotNull().isCloseTo(30, 1e-9);
    });

    test('an explicit degree is converted exactly once in both modes', () {
      for (final mode in MathAngleMode.values) {
        check(
          _try(r'\sin(90\degree)', angleMode: mode).value,
          because: '$mode',
        ).isNotNull().isCloseTo(1, 1e-12);
        check(
          _try(r'\sin(90^{\circ})', angleMode: mode).value,
          because: '$mode',
        ).isNotNull().isCloseTo(1, 1e-12);
        check(
          _try(r'\cos(180\degree)', angleMode: mode).value,
          because: '$mode',
        ).isNotNull().isCloseTo(-1, 1e-12);
      }
    });

    test('exact poles fail at the function node in degrees mode', () {
      for (final latex in <String>[
        r'\tan(90)',
        r'\sec(90)',
        r'\csc(180)',
        r'\cot(180)',
        r'\tan(270)',
      ]) {
        _expectFailureAt(
          _try(latex, angleMode: MathAngleMode.degrees),
          _expr(latex).nodeId,
        );
      }
      check(
        () => _buildExpr(
          r'\tan(90)',
          angleMode: MathAngleMode.degrees,
        ).evaluate(),
      ).throws<StateError>();
    });

    test('absolute value preserves explicit degrees', () {
      for (final mode in MathAngleMode.values) {
        check(
          _try(r'\sin(\left|-90\degree\right|)', angleMode: mode).value,
        ).isNotNull().isCloseTo(1, 1e-12);
        const pole = r'\tan(\left|-90\degree\right|)';
        _expectFailureAt(_try(pole, angleMode: mode), _expr(pole).nodeId);
      }
    });

    test('an explicit-degree pole also fails in radians mode', () {
      _expectFailureAt(
        _try(r'\tan(90\degree)'),
        _expr(r'\tan(90\degree)').nodeId,
      );
    });

    test('angles near a degree pole keep their finite values', () {
      final evaluation = _try(
        r'\tan(45.001)',
        angleMode: MathAngleMode.degrees,
      );
      check(evaluation.isSuccess).isTrue;
      check(
        evaluation.value,
      ).isNotNull().isCloseTo(math.tan((45.001 / 180) * math.pi), 1e-9);
    });

    test('each nested trig function reads its own argument', () {
      // cos(0) is 1 in either unit; the outer sin then reads 1 degree.
      check(
        _try(r'\sin(\cos(0))', angleMode: MathAngleMode.degrees).value,
      ).isNotNull().isCloseTo(math.sin(math.pi / 180), 1e-12);
    });

    test('hyperbolic functions never change with the mode', () {
      for (final latex in <String>[
        r'\sinh(1)',
        r'\cosh(1)',
        r'\tanh(1)',
        r'\coth(1)',
        r'\tanh(1000)',
      ]) {
        check(
          _try(latex, angleMode: MathAngleMode.degrees).value,
          because: latex,
        ).equals(_try(latex).value);
      }
      check(
        _try(r'\sinh(1000)', angleMode: MathAngleMode.degrees).isSuccess,
      ).isFalse;
    });

    test('the mode is an adapter setting, not part of the JSON', () {
      final restored = MathExportJson.fromJson(
        MathExportJson.toJson(_expr(r'\sin(90)')),
      );
      final degrees = MathExpressionsAdapter(
        angleMode: MathAngleMode.degrees,
      ).build(restored);
      check(degrees.tryEvaluate().value).isNotNull().isCloseTo(1, 1e-12);
      final radians = MathExpressionsAdapter().build(restored);
      check(
        radians.tryEvaluate().value,
      ).isNotNull().isCloseTo(math.sin(90), 1e-12);
    });

    test('a JSON-decoded explicit degree is not converted twice', () {
      final restored = MathExportJson.fromJson(
        MathExportJson.toJson(_expr(r'\sin(90\degree)')),
      );
      final result = MathExpressionsAdapter(
        angleMode: MathAngleMode.degrees,
      ).build(restored);
      check(result.tryEvaluate().value).isNotNull().isCloseTo(1, 1e-12);
    });

    test('build keeps succeeding in degrees mode', () {
      check(
        _build(r'\sin(x)', angleMode: MathAngleMode.degrees).isSuccess,
      ).isTrue;
      check(
        _build(r'\sin(x)', angleMode: MathAngleMode.degrees).variables,
      ).deepEquals(<String>{'x'});
    });

    test('degree mode preserves degree units through floor, ceil and sqrt', () {
      for (final latex in <String>[
        r'\sin(\lfloor 90^{\circ}\rfloor)',
        r'\sin(\lceil 89.5^{\circ}\rceil)',
        r'\sin(\sqrt{(90^{\circ})^2})',
      ]) {
        check(
          _build(latex, angleMode: MathAngleMode.degrees).tryEvaluate().value,
          because: latex,
        ).isNotNull().isCloseTo(1, 1e-12);
      }
    });

    test('unparenthesised trig products evaluate as products', () {
      final result = _build(r'\sin x\cos x');
      check(result.isSuccess).isTrue;
      check(
        result.tryEvaluate(variables: const <String, double>{'x': 2}).value,
      ).isNotNull().isCloseTo(math.sin(2) * math.cos(2), 1e-12);
    });
  });
}
