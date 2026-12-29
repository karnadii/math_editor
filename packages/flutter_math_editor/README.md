# flutter_math_editor

[Live web demo](https://karnadii.github.io/math_editor/)

Native Flutter widgets and render objects for a WYSIWYG math editor. Rendering
uses `katex_layout`, a Dart port of KaTeX; there is no WebView or JavaScript.
The on-screen keyboard is a separate package,
`flutter_math_editor_keyboard`.

## Screenshots

| | |
| --- | --- |
| ![Light Material 3 MathField](screenshots/editor_light.png)<br>**Light theme** — integrals, fractions, radicals and active caret. | ![Dark Material 3 MathField](screenshots/editor_dark.png)<br>**Dark theme** — matrices, selection highlight and Euler identity. |
| ![Chemistry and soft wrap](screenshots/chemistry_and_wrap.png)<br>**Chemistry & soft wrap** — `\ce{...}` reactions and multi-line wrapping. | |

## Entry points

`package:flutter_math_editor/flutter_math_editor.dart` is the public barrel,
and it lists its exports explicitly. The main ones are:

- `MathField` and `MathFormField` — the editable field and its form wrapper.
- `MathEditingController` — document, selection, history and clipboard state.
- `EditableMath` and `MathView` — the field without Material, and read-only
  math.
- `MathFieldStyle`, `MathFieldThemeData`, `MathRenderStyle` and
  `MathKeyboardType` — styling and input-type selection.
- `SpokenMath`, `SpokenMathStrings` and `registerKatexFontLicense`.

`package:flutter_math_editor/editor_internals.dart` is for the keyboard package
of this repository. It can change in any release, so please don't import it.

## Usage

```dart
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:material_ui/material_ui.dart';

void main() => runApp(const EditorApp());

class EditorApp extends StatefulWidget {
  const EditorApp({super.key});

  @override
  State<EditorApp> createState() => _EditorAppState();
}

class _EditorAppState extends State<EditorApp> {
  final MathEditingController _controller = MathEditingController(
    initialLatex: r'\frac{a}{b}',
  );
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: MathField(
            keyboardType: MathKeyboardType.custom,
            controller: _controller,
            focusNode: _focusNode,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            onChanged: (String latex) {},
          ),
        ),
      ),
    );
  }
}
```

`MathKeyboardViewInsets`, from `flutter_math_editor_keyboard`, shows the
on-screen keyboard for the `MathField`s below it. If you omit the host, set
`keyboardType` to `MathKeyboardType.system` for the system keyboard or
`MathKeyboardType.none` for hardware input only.
`MathField`'s `decoration` uses `InputDecoration` from
`package:material_ui/material_ui.dart` (not `package:flutter/material.dart`);
widgets-only hosts or apps using Flutter's older `material.dart` can use
`EditableMath` and `MathView` directly without `material_ui`.
In `custom` mode the hosted keyboard stays visible inside `\text{}` bodies and
raw-LaTeX source sessions; the device keyboard is only raised for an explicit
`MathKeyboardType.system`. `allowDeviceKeyboard` (default true) keeps a header
switch to the device keyboard; set it to false to remove that escape hatch.

### Calculator controls and graphing hosts

The square key opens an editable base on an empty field or after an operator.
Long-press keys marked with three dots for more choices. On the f(x) page,
hold the integral key to insert a derivative with respect to x. A selection
becomes its body. Numeric differentiation requires a host or CAS.

Call `controllers.exportExpressionRows()` for a one-time export, or use
`MathExpressionListExportController(controllers: controllers)` and listen for
changes. Call `setControllers` when rows are added or removed. Dispose the
tracker separately from the field controllers. The playground demonstrates
evaluating a call against the current definitions and switching angle modes.

A rejected paste leaves content, selection and undo history unchanged.
Listen to `repaintNotifier` and display `lastPasteDiagnostic?.message` to
explain a size or nesting error. The next accepted paste clears it.

## Text in other languages

The KaTeX fonts have Latin letters and math symbols. The letters of any other
script in `\text{…}`, such as Thai, Hindi, Arabic or Japanese, come from the
fonts of the device. If a device has no font for a script, bundle one and name
it in your theme, or in a `DefaultTextStyle` around the field:

```dart
MaterialApp(
  theme: ThemeData(
    fontFamilyFallback: const ['Noto Sans Javanese', 'Noto Sans Sundanese'],
  ),
)
```

Flutter only uses a bundled font that is named. The fonts you name come before
those of the device. Android has fonts for Javanese, Sundanese and Balinese;
Apple lists them as available to documents only, so bundle them for iPhones.

## Font license

The KaTeX fonts bundled in `fonts/` are licensed under the SIL Open Font
License 1.1 (`fonts/OFL.txt`). Call `registerKatexFontLicense()` once at
startup, before `runApp`, so `showLicensePage()` lists the license:

```dart
import 'package:flutter_math_editor/flutter_math_editor.dart';

void main() {
  registerKatexFontLicense();
  runApp(const EditorApp()); // The app from Usage above.
}
```
