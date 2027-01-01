## 0.1.2

- Avoid unsolicited clipboard reads on web (`focus`, `autofocus`, collapsed
  toolbar, and right-click menu) so browsers like Firefox do not pop up a
  native "Paste" menu when clicking a `MathField`.
- Use metadata-only `Clipboard.hasStrings()` checks for `SystemMathClipboard`
  focus and selection-toolbar probing on native platforms so iOS 16+ and
  Android 12+ do not show paste prompts or notifications before the user
  pastes.
- Switch hardware shortcut maps from `LogicalKeySet` to `SingleActivator` so
  macOS key-guard delays (`Cmd+A` followed by `Cmd+C`/`Cmd+X`), overlapping
  chords, and NumLock do not drop shortcuts.
- Support native browser paste (`Cmd+V` on Apple, `Ctrl+V` elsewhere) on web
  even under virtual-keyboard (`custom`) and `none` modes by mounting a live
  DOM `<input inputmode="none">` paste target and routing native paste deltas
  through LaTeX paste decoding.
- Temporarily suppress the native browser context menu during secondary clicks
  inside `MathField` on web, restoring it afterwards for the rest of the page.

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
