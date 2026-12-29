## 0.1.1

- Stop unparenthesised function arguments (`\sin x\cos x`, `\ln x\ln y`,
  `\sin x(x+1)`) before a following function or parenthesised group instead of
  swallowing it into the first function's argument.
- Document the unparenthesised function argument rule in the README and add an
  `example/example.dart`.

## 0.1.0

First release.

- The document model: immutable math nodes, positions and selections.
- Editing without Flutter: smart input, `\command` typing, matrices, caret
  movement, undo and paste repair.
- LaTeX in and out. What the editor can't show as a structure stays as it was
  written.
- `\ce{}` chemistry, and `MathConstructPolicy` to choose what a field accepts.
- `export.dart`: an expression tree with positioned errors, function
  definitions and a MathJSON format, for apps that calculate.
