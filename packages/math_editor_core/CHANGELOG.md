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
