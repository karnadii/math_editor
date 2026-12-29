# math_editor_core

Pure-Dart foundation for the native WYSIWYG math editor: the immutable math
AST, the selection and editing model, snapshot undo, the LaTeX codec and the
neutral export tree. It has no Flutter dependency.

## Entry points

`package:math_editor_core/math_editor_core.dart` is the public barrel. The
main areas are:

- **Model:** `MathDocument`, `MathSlot`, the sealed `MathNode` hierarchy
  (`SymbolNode`, `FractionNode`, `RadicalNode`, `ScriptNode`, `DelimiterNode`,
  `BigOpNode`, `MatrixNode`, `RawLatexNode`, `ChemistryNode`, ...),
  `MathConstructPolicy`, `IdGenerator` and `MathSymbolRegistry`.
- **Selection and editing** include `MathPosition`, `MathSelection`,
  `SlotSegment`, `EditorState`, `CommandCatalogue` and `MathPasteNormalizer`.
- **LaTeX conversion** uses `LatexCodec`, `mathDocumentFromLatex` and
  `MathDocumentLatexX.toLatex`.

Two focused sub-entrypoints sit beside the barrel:

- `package:math_editor_core/export.dart` publishes only the export pipeline
  (converter, tree, options, errors and the MathJSON codec). It is public API,
  covered by the package's semantic versioning; the primary barrel does not re-export these names.
- `package:math_editor_core/editor_internals.dart` is not host API and
  carries no stability promise: names there may be added, renamed or removed
  in any release, including a patch release, without a deprecation cycle.

The optional `math_expressions` adapter lives in `math_editor_expressions`.

## Calculator input and graphing rows

Use `MathExpressionListExporter().exportDocuments(documents)` for a graphing
document. It discovers function definitions before converting calls, so
`f(3)` can precede `f(x)=x^2`. Check each row’s errors and the list diagnostics
for duplicate definitions and incorrect argument counts. A host supplies the
numeric handlers or a CAS. Ordinary `x(x+1)` remains multiplication.

Calculator input ends a numeric exponent before the next factor. Type
`x^12y` for x¹² times y and `x^(12y)` to include y in the exponent. Explicit
LaTeX keeps TeX grouping. Adjacent `!!` exports as `DoubleFactorial`. To apply
ordinary factorial twice, use `(3!)!`. An unparenthesised function such as
`\sin 2x` consumes adjacent monomial factors (`sin(2x)`), but stops before a
following function or parenthesised group, so `\sin x\cos x` and `\sin x(x+1)`
multiply `\sin(x)` by what follows.

Paste accepts up to 100,000 UTF-16 code units and lexical depth 128.
Direct LaTeX decoding accepts up to 1,048,576 units and depth 512.
These lexical checks count both the command and bracket in `\left(`.
MathJSON accepts up to 128 nested lists and 100,000 values. Hosts can
inspect `MathPasteDocument.diagnostic` and `LatexDecodeException.limitDiagnostic`.

## Usage

```dart
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  final document = mathDocumentFromLatex(r'\frac{a+b}{2}');
  print(LatexCodec.encode(document)); // \frac{a+b}{2}
}
```
