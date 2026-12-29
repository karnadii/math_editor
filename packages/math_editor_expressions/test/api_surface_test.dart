import 'dart:io';

import 'package:checks/checks.dart';
import 'package:test/test.dart';

void main() {
  test('the barrel exports exactly the curated adapter surface', () {
    final source = File('lib/math_editor_expressions.dart').readAsStringSync();
    final exports = RegExp(
      r"export\s+'[^']+'\s*show\s+([^;]+);",
      dotAll: true,
    ).allMatches(source);
    check(exports.length).equals(1);
    final names = exports.single
        .group(1)!
        .split(',')
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    check(names).deepEquals(<String>{
      'MathAngleMode',
      'MathExpressionsAdapter',
      'MathExpressionsError',
      'MathExpressionsErrorCode',
      'MathExpressionsEvaluation',
      'MathExpressionsEvaluationError',
      'MathExpressionsEvaluationErrorCode',
      'MathExpressionsResult',
    });
  });
}
