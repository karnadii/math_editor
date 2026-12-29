# math_editor_expressions

Optional adapter from `math_editor_core`'s neutral export tree to
[`math_expressions`](https://pub.dev/packages/math_expressions) 3.x.

The adapter never parses LaTeX. It walks the neutral tree produced by
`MathExportConverter`, builds library objects, records the node id behind each
object, and reports constructs that need a CAS with the node that caused the
failure.

## Entry points

`package:math_editor_expressions/math_editor_expressions.dart` exports
`MathExpressionsAdapter`, `MathExpressionsResult`, `MathExpressionsError`,
`MathExpressionsErrorCode` and `MathAngleMode`, plus the evaluation types
`MathExpressionsEvaluation`, `MathExpressionsEvaluationError` and
`MathExpressionsEvaluationErrorCode`.

## Usage

```dart
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_expressions/math_editor_expressions.dart';

void main() {
  final document = mathDocumentFromLatex(r'2x + 1');
  final exported = MathExportConverter().convertDocument(document);
  final node = exported.node;
  if (node == null) return;

  final result = MathExpressionsAdapter().build(node);
  if (!result.isSuccess) {
    for (final error in result.errors) {
      print('${error.code}: ${error.message} at ${error.nodeId}');
    }
    return;
  }

  final value = result.tryEvaluate(variables: <String, num>{'x': 2});
  print(value.value ?? value.errors);
}
```

`MathExpressionsResult.nodeIds` maps every built object back to its neutral
`nodeId`; `MathField` hosts pass those ids to
`MathEditingController.setErrorNodeIds` to highlight and announce a failure.
`tryEvaluate` never throws; `evaluate` remains for hosts that prefer an
exception.

## Scalar evaluation

Use `tryEvaluate()` for a finite real result or a structured error with the
offending node ID when available. `evaluate()` throws `StateError` for domain
violations and propagates host callback exceptions. Both check intermediate
results and reject vectors in scalar expressions. Factorials require integer
operands from 0 through 170.

Adjacent postfix factorials are the double factorial, a distinct node from
repeated factorial: `3!!` is the product `3 * 1` and returns 3, `5!!` returns
15, while a grouped `(3!)!` applies the factorial twice and returns 720.
Three adjacent `!!!` have no unambiguous grouping, so the converter rejects
them with a positioned error; write `(x!)!!` or `(x!!)!` instead. Double
factorials require a non-negative integer operand whose result fits in a
double, and fail at the double-factorial node otherwise.

## Inverse functions

`\sin^{-1}x` is the inverse function, like `\arcsin x`. The exporter reports it
in `MathExportResult.ambiguities` together with the other reading, `1/sin(x)`,
and `MathExportOptions.inverseNotation` changes the default. `acot` returns
values between 0 and π, so `acot(-1)` is 3π/4.

## Mixed numbers

`3\frac{1}{2}` is 3.5. The exporter reports it in
`MathExportResult.ambiguities` together with the product, 1.5, and
`MathExportOptions.mixedNumberNotation` changes the default.

## Angle mode

`MathExpressionsAdapter` takes an `angleMode` (`MathAngleMode.radians` by
default, or `MathAngleMode.degrees`).
In degrees mode the arguments of `sin`, `cos`, `tan`, `sec`, `csc` and
`cot` are read as degrees and `asin`, `acos`, `atan`, `asec`, `acsc` and
`acot` return degrees, so `sin(90)` is 1 and `asin(1)` is 90. Poles stay exact: `tan(90)`,
`sec(90)`, `csc(180)` and `cot(180)` fail at the function node in degrees
mode, just as radian poles do in radians mode. Hyperbolic functions are
unitless and are never converted in either mode.

Explicit degrees (`90\degree` or `90^{\circ}`) convert once in either mode.
In DEG mode the degree unit inside a circular argument has magnitude one
before arithmetic, so both `sin(90°)` and `sin(30° + 60°)` equal one.
The angle mode is an evaluation setting of the adapter, not part of the
exported tree or its JSON, so the same exported node can be evaluated in
either mode by building it with a differently configured adapter.

The exposed `expression` remains a `math_expressions` tree for symbolic work
and vector access. Passing it directly to another evaluator uses that
evaluator's domain and resource rules. In particular, the upstream
`RealEvaluator` does not enforce the factorial bound above.
