import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:test/test.dart';

// `\sin^{-1}x` and the inverse functions it can name.

MathExpressionsEvaluation _try(
  String latex, {
  Map<String, num> variables = const <String, num>{},
  MathAngleMode angleMode = MathAngleMode.radians,
  MathInverseNotation inverseNotation = MathInverseNotation.inverseFunction,
}) {
  final result = MathExportConverter(
    options: MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
      inverseNotation: inverseNotation,
    ),
  ).convertDocument(LatexCodec.decode(latex));
  check(result.errors, because: latex).isEmpty;
  return MathExpressionsAdapter(
    angleMode: angleMode,
  ).build(result.node!).tryEvaluate(variables: variables);
}

double _value(
  String latex, {
  Map<String, num> variables = const <String, num>{},
  MathAngleMode angleMode = MathAngleMode.radians,
  MathInverseNotation inverseNotation = MathInverseNotation.inverseFunction,
}) {
  final evaluation = _try(
    latex,
    variables: variables,
    angleMode: angleMode,
    inverseNotation: inverseNotation,
  );
  check(evaluation.errors, because: latex).isEmpty;
  return evaluation.value!;
}

void main() {
  test('sin^{-1} is arcsin, and 1/sin when the host says so', () {
    check(_value(r'\sin^{-1}(1)')).isCloseTo(math.pi / 2, 1e-15);
    check(_value(r'\sin^{-1}(1)')).equals(_value(r'\arcsin(1)'));
    check(
      _value(r'\sin^{-1}(1)', inverseNotation: MathInverseNotation.reciprocal),
    ).isCloseTo(1 / math.sin(1), 1e-15);
    check(_value(r'\sin(1)^{-1}')).isCloseTo(1 / math.sin(1), 1e-15);
    check(
      _value(r'\sin^{-1}(1)', angleMode: MathAngleMode.degrees),
    ).isCloseTo(90, 1e-12);
  });

  test('known values', () {
    final known = <String, double>{
      r'\sec^{-1}(2)': math.pi / 3,
      r'\sec^{-1}(-2)': 2 * math.pi / 3,
      r'\csc^{-1}(2)': math.pi / 6,
      r'\csc^{-1}(-2)': -math.pi / 6,
      r'\cot^{-1}(1)': math.pi / 4,
      r'\cot^{-1}(0)': math.pi / 2,
      // Between 0 and pi, not -pi/4.
      r'\cot^{-1}(-1)': 3 * math.pi / 4,
      r'\sinh^{-1}(1)': math.log(1 + math.sqrt2),
      r'\sinh^{-1}(-1)': -math.log(1 + math.sqrt2),
      r'\cosh^{-1}(1)': 0,
      r'\cosh^{-1}(2)': math.log(2 + math.sqrt(3)),
      r'\tanh^{-1}(0.5)': math.log(3) / 2,
      r'\tanh^{-1}(-0.5)': -math.log(3) / 2,
      r'\coth^{-1}(2)': math.log(3) / 2,
      r'\coth^{-1}(-2)': -math.log(3) / 2,
    };
    for (final MapEntry(key: latex, value: expected) in known.entries) {
      check(_value(latex), because: latex).isCloseTo(expected, 1e-15);
    }
  });

  test('each one undoes its function', () {
    const functions = <String, double>{
      r'\sec': 1.2,
      r'\csc': 1.2,
      r'\cot': 2.5,
      r'\sinh': -3.7,
      r'\cosh': 3.7,
      r'\tanh': 0.9,
      r'\coth': 0.9,
    };
    for (final MapEntry(key: name, value: x) in functions.entries) {
      check(
        _value(
          '$name^{-1}\\left($name\\left(x\\right)\\right)',
          variables: <String, num>{'x': x},
        ),
        because: name,
      ).isCloseTo(x, 1e-12);
    }
  });

  test('tiny and huge arguments keep their digits', () {
    for (final name in <String>[r'\sinh', r'\tanh']) {
      final value = _value(
        '$name^{-1}x',
        variables: const <String, num>{'x': 1e-17},
      );
      check(value, because: name).equals(1e-17);
    }
    check(
      _value(r'\sinh^{-1}x', variables: const <String, num>{'x': -1e200}),
    ).isCloseTo(-(200 * math.ln10 + math.ln2), 1e-10);
    check(
      _value(r'\cosh^{-1}x', variables: const <String, num>{'x': 1e200}),
    ).isCloseTo(200 * math.ln10 + math.ln2, 1e-10);
    check(
      _value(r'\coth^{-1}x', variables: const <String, num>{'x': 1e17}) * 1e17,
    ).isCloseTo(1, 1e-12);
    check(
      _value(r'\cot^{-1}x', variables: const <String, num>{'x': 1e17}) * 1e17,
    ).isCloseTo(1, 1e-12);
  });

  test('outside the domain is an error, not NaN', () {
    for (final latex in <String>[
      r'\sin^{-1}(2)',
      r'\cos^{-1}(-2)',
      r'\sec^{-1}(0.5)',
      r'\sec^{-1}(0)',
      r'\csc^{-1}(0)',
      r'\cosh^{-1}(0.5)',
      r'\tanh^{-1}(1)',
      r'\tanh^{-1}(-1)',
      r'\coth^{-1}(1)',
      r'\coth^{-1}(0)',
    ]) {
      final evaluation = _try(latex);
      check(evaluation.isSuccess, because: latex).isFalse;
      check(evaluation.errorNodeIds, because: latex).isNotEmpty;
    }
  });

  test('angles follow the mode, hyperbolic functions do not', () {
    const degrees = <String, double>{
      r'\sec^{-1}(2)': 60,
      r'\csc^{-1}(2)': 30,
      r'\cot^{-1}(-1)': 135,
    };
    for (final MapEntry(key: latex, value: expected) in degrees.entries) {
      check(
        _value(latex, angleMode: MathAngleMode.degrees),
        because: latex,
      ).isCloseTo(expected, 1e-12);
    }
    for (final latex in <String>[
      r'\sinh^{-1}(1)',
      r'\cosh^{-1}(2)',
      r'\tanh^{-1}(0.5)',
      r'\coth^{-1}(2)',
    ]) {
      check(
        _value(latex, angleMode: MathAngleMode.degrees),
        because: latex,
      ).equals(_value(latex));
    }
  });
}
