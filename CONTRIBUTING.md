# Contributing

Thanks for your help. For a larger change, please open an issue first.

## Setup

You need Flutter 3.47 or later. CI uses Flutter 3.50.2.

```sh
git clone --recurse-submodules https://github.com/karnadii/math_editor.git
cd math_editor
dart pub get
```

If you already cloned without submodules, run
`git submodule update --init --recursive`.

## Where things are

| Path | What it is |
| :--- | :--- |
| `packages/math_editor_core` | Plain Dart: document model, editing, LaTeX, expression tree |
| `packages/math_editor_expressions` | Plain Dart: adapter for `math_expressions` |
| `packages/flutter_math_editor` | Flutter widgets, layout and painting |
| `packages/flutter_math_editor_keyboard` | The on-screen keyboard |
| `packages/flutter_math_editor/example` | The example app |
| `vendor/katex` | The [`katex_layout`](https://github.com/karnadii/katex) submodule |

Imports go one way: keyboard → editor → core → `katex_layout`. Tests check
this. Changes to `katex_layout` go to its own repository.

## Checks

```sh
tool/check.sh
```

It runs the analyzer, the formatter and all tests. To test one package:

```sh
(cd packages/math_editor_core && dart test)
(cd packages/flutter_math_editor && flutter test)
```

Some tests compare the painted result with reference images (`--tags golden`).
Text looks a little different on each system, so macOS and Linux have their own
images. The Linux ones are out of date. If you change how something looks,
redraw the images of your system and look at them before you commit:

```sh
flutter test --tags golden --update-goldens
```

## Style

- Format with `dart format`, 80 columns.
- Add a test with every change in behavior. Use `package:checks` and
  hand-written fakes, not mocks.
- Document public names.
- Keep dependencies few. Please ask before you add one.

## License

By contributing you agree that your work is licensed under the
[MIT License](LICENSE). Sign your commits off with `git commit -s` to certify
the [Developer Certificate of Origin](https://developercertificate.org/).
