## 0.1.1

- Preserve degree-unit handling through `floor`, `ceil`, `round` and
  `RootExpression` (`\sqrt{...}`) inside circular trigonometric calls in
  degree mode.
- Update `math_editor_core` dependency to `^0.1.1` and add `example/example.dart`.

## 0.1.0

First release.

- `MathExpressionsAdapter` turns the expression tree of `math_editor_core` into
  `math_expressions` 3.x objects.
- Evaluation with variables, in radians or degrees. Every error names the part
  of the formula that caused it.
