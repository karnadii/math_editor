import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:test/test.dart';

// `\sin -x` evaluates like `\sin(-x)`.

MathExpressionsEvaluation _evaluate(
  String latex, {
  required MathAngleMode angleMode,
}) {
  final result = MathExportConverter(
    options: const MathExportOptions(
      entryPoint: MathExportEntryPoint.expression,
    ),
  ).convertDocument(LatexCodec.decode(latex));
  check(result.errors, because: latex).isEmpty;
  return MathExpressionsAdapter(
    angleMode: angleMode,
  ).build(result.node!).tryEvaluate(variables: const <String, num>{'x': 3});
}

void main() {
  test('known values in radians', () {
    final known = <String, double>{
      r'\sin -1': -math.sin(1),
      r'\sin -x^2': math.sin(-9),
      r'\sin -2x+1': math.sin(-6) + 1,
      r'\cos -x-1': math.cos(3) - 1,
      r'\sin^{-1} -1': -math.pi / 2,
      r'\exp -x': math.exp(-3),
    };
    for (final MapEntry(key: latex, value: expected) in known.entries) {
      final evaluation = _evaluate(latex, angleMode: MathAngleMode.radians);
      check(evaluation.errors, because: latex).isEmpty;
      check(evaluation.value!, because: latex).isCloseTo(expected, 1e-14);
    }
  });

  test('known values in degrees', () {
    const known = <String, double>{
      r'\sin -30': -0.5,
      r'\sin -30^\circ': -0.5,
      r'\cos -60': 0.5,
      r'\tan -45+1': 0,
      r'\sin^{-1} -1': -90,
    };
    for (final MapEntry(key: latex, value: expected) in known.entries) {
      final evaluation = _evaluate(latex, angleMode: MathAngleMode.degrees);
      check(evaluation.errors, because: latex).isEmpty;
      check(evaluation.value!, because: latex).isCloseTo(expected, 1e-12);
    }
  });

  test('a negative logarithm or root is a domain error', () {
    for (final latex in <String>[
      r'\ln -1',
      r'\log -1',
      r'\log_2 -8',
      r'\operatorname{sqrt} -4',
    ]) {
      final evaluation = _evaluate(latex, angleMode: MathAngleMode.radians);
      check(evaluation.value, because: latex).isNull;
      check(
        evaluation.errors.single.code,
        because: latex,
      ).equals(MathExpressionsEvaluationErrorCode.evaluationFailed);
      check(evaluation.errorNodeIds, because: latex).isNotEmpty;
    }
  });
}
