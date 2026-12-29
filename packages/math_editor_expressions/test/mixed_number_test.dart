import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';
import 'package:test/test.dart';

// `3\frac{1}{2}` is 3.5, and 1.5 for a host that asks for the product.

num? _value(MathExpression expression) => MathExpressionsAdapter()
    .build(expression)
    .tryEvaluate(variables: const <String, num>{'x': 10})
    .value;

MathExportResult _export(
  String latex, [
  MathMixedNumberNotation notation = MathMixedNumberNotation.mixedNumber,
]) => MathExportConverter(
  options: MathExportOptions(
    entryPoint: MathExportEntryPoint.expression,
    mixedNumberNotation: notation,
  ),
).convertDocument(LatexCodec.decode(latex));

void main() {
  // The value, and the value of the same formula read as a product.
  final known = <String, (double, double)>{
    r'3\frac{1}{2}': (3.5, 1.5),
    r'-3\frac{1}{2}': (-3.5, -1.5),
    r'3\frac{1}{2}+1': (4.5, 2.5),
    r'1\frac{1}{2}+2\frac{1}{4}': (3.75, 1),
    r'2\frac{3}{4}x': (27.5, 15),
    r'7\div3\frac{1}{2}': (2, 7 / 3 / 2),
    r'3\frac{1}{2}^2': (12.25, 0.75),
    r'\sqrt{2\frac{1}{4}}': (1.5, math.sqrt(0.5)),
    r'4^{1\frac{1}{2}}': (8, 2),
  };
  for (final MapEntry(key: latex, value: (mixed, product)) in known.entries) {
    test('$latex is $mixed, or $product as a product', () {
      check(
        _value(_export(latex).node! as MathExpression),
      ).isNotNull().isCloseTo(mixed, 1e-14);
      check(
        _value(
          _export(latex, MathMixedNumberNotation.product).node!
              as MathExpression,
        ),
      ).isNotNull().isCloseTo(product, 1e-14);
    });
  }

  test('both readings that the result reports can be evaluated', () {
    final ambiguity = _export(r'3\frac{1}{2}').ambiguities.single;
    check(_value(ambiguity.reading)).equals(3.5);
    check(_value(ambiguity.alternatives.single)).equals(1.5);
  });

  test('a saved export keeps its value', () {
    // JSON from before the change names the product.
    final old = MathExportJson.fromJson(<Object>[
      'Multiply',
      3,
      <Object>['Divide', 1, 2],
    ]);
    check(_value(old as MathExpression)).equals(1.5);
  });
}
