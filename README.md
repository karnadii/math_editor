# Flutter Math Editor

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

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
[`katex_layout`](https://github.com/karnadii/katex/tree/main/packages/katex_layout),
a Dart port of KaTeX.

> **Not on pub.dev yet.** Version 0.1.0 is being prepared. Until then, use the
> packages from source as shown below.

## Packages

| Package | What it is |
| :--- | :--- |
| [`flutter_math_editor`](packages/flutter_math_editor) | `MathField` to edit, `MathView` to show a formula, and the controller. |
| [`flutter_math_editor_keyboard`](packages/flutter_math_editor_keyboard) | The on-screen keyboard. |
| [`math_editor_core`](packages/math_editor_core) | The document model, editing rules, LaTeX and the expression tree, in plain Dart. |
| [`math_editor_expressions`](packages/math_editor_expressions) | Evaluates formulas with `math_expressions`. |

## Try it

`katex_layout` is a git submodule, so clone with submodules. You need Flutter
3.47 or later.

```sh
git clone --recurse-submodules https://github.com/karnadii/math_editor.git
cd math_editor
dart pub get
cd packages/flutter_math_editor/example
flutter run
```

## Use it from source

Add the packages as path dependencies. `katex_layout` needs an override until
it is on pub.dev:

```yaml
dependencies:
  flutter_math_editor:
    path: ../math_editor/packages/flutter_math_editor
  flutter_math_editor_keyboard:
    path: ../math_editor/packages/flutter_math_editor_keyboard

dependency_overrides:
  katex_layout:
    path: ../math_editor/vendor/katex/packages/katex_layout
  math_editor_core:
    path: ../math_editor/packages/math_editor_core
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
