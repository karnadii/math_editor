## 0.1.1

- Guard the literal-text layout fallback so `MathView` and `MathField` never
  throw on control characters or lone surrogates.
- Update `math_editor_core` dependency to `0.1.1`.
- Document the `material_ui` `InputDecoration` requirement in the README and
  remove stale `advanced.dart` / `reference/pin.json` doc references.

## 0.1.0

First release.

- `MathField` and `MathFormField` to edit, `MathView` to show a formula, and
  `MathEditingController`.
- A caret in two dimensions, selection by touch and mouse, a context menu,
  `\command` completion, and LaTeX editing by double tap.
- `\text{}` with the phone's keyboard and input methods, in any script.
- Optional line breaks for long formulas.
- Spoken math and caret announcements for screen readers, which an app can
  translate.
- The KaTeX fonts, and their license on Flutter's license page.
