# Flutter Math Editor

[![pub package](https://img.shields.io/pub/v/flutter_math_editor.svg)](https://pub.dev/packages/flutter_math_editor)
[![CI](https://github.com/karnadii/math_editor/actions/workflows/ci.yml/badge.svg)](https://github.com/karnadii/math_editor/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

[Live web demo](https://karnadii.github.io/math_editor/)

A math editor for Flutter that shows the formula while you type it. It is
written in Dart, without a WebView, JavaScript or native code.

- Tap to place the caret, drag to select, and move in two dimensions.
- Type `/`, `^`, `_`, `(` or a `\command`, or paste LaTeX.
- Double-tap a formula to edit its LaTeX.
- Matrices, piecewise functions, `\text{}` in any script, and `\ce{}` chemistry.
- An on-screen math keyboard with search and 37 text languages.
- Spoken math and caret announcements for screen readers.
- LaTeX in and out, and an expression tree for apps that calculate.

Formulas are laid out by
[`katex_layout`](https://pub.dev/packages/katex_layout),
a Dart port of KaTeX.

## Screenshots

| | |
| --- | --- |
| ![Light Material 3 MathField](packages/flutter_math_editor/screenshots/editor_light.png)<br>**MathField (light)** — integrals, fractions, radicals and active caret. | ![Dark Material 3 MathField](packages/flutter_math_editor/screenshots/editor_dark.png)<br>**MathField (dark)** — matrices and selection highlight. |
| ![Chemistry and soft wrap](packages/flutter_math_editor/screenshots/chemistry_and_wrap.png)<br>**Chemistry & soft wrap** — `\ce{...}` reactions and multi-line formulas. | ![On-screen math keyboard](packages/flutter_math_editor_keyboard/screenshots/keyboard_123_light.png)<br>**MathKeyboard** — numbers, structures and long-press alternates. |
| ![Functions page in dark mode](packages/flutter_math_editor_keyboard/screenshots/keyboard_fx_dark.png)<br>**Functions & calculus** — sums, integrals, matrices and piecewise cases. | ![Formula search panel](packages/flutter_math_editor_keyboard/screenshots/keyboard_search_light.png)<br>**Search** — searchable functions, templates and symbols. |

## Packages

| Package | What it is |
| :--- | :--- |
| [`flutter_math_editor`](packages/flutter_math_editor) | `MathField` to edit, `MathView` to show a formula, and the controller. |
| [`flutter_math_editor_keyboard`](packages/flutter_math_editor_keyboard) | The on-screen keyboard. |
| [`math_editor_core`](packages/math_editor_core) | The document model, editing rules, LaTeX and the expression tree, in plain Dart. |
| [`math_editor_expressions`](packages/math_editor_expressions) | Evaluates formulas with `math_expressions`. |

## Try it

Try the [live web demo](https://karnadii.github.io/math_editor/), or run the
example app locally (Flutter 3.47 or later):

```sh
git clone https://github.com/karnadii/math_editor.git
cd math_editor
dart pub get
cd packages/flutter_math_editor/example
flutter run
```

## Install from pub.dev

```yaml
dependencies:
  flutter_math_editor: ^0.1.1
  flutter_math_editor_keyboard: ^0.1.0-dev.2
```

## Platforms

| Platform | Status |
| :--- | :--- |
| macOS, Linux | Tested with the example app. |
| Web | Tested in Chrome, with CanvasKit and Skwasm. |
| Android | Tested on a phone. |
| iOS, Windows | Not tested on a device yet. |

See the [roadmap](ROADMAP.md) for what comes next.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Please report security problems
privately, as described in [SECURITY.md](SECURITY.md).

## License

MIT, see [LICENSE](LICENSE). The KaTeX fonts use the SIL Open Font License 1.1.
[NOTICE](NOTICE) lists the third-party parts.
