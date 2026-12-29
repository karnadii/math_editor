# flutter_math_editor_keyboard

[Live web demo](https://karnadii.github.io/math_editor/)

The on-screen keyboard for `MathField` of
[`flutter_math_editor`](https://github.com/karnadii/math_editor/tree/main/packages/flutter_math_editor).

- Pages for numbers, letters, Greek and functions. Hold a key for more choices.
- A search for functions, structures, symbols and past formulas.
- A regular keyboard for words, in 37 languages.
- Your own layouts, colors and decimal separator.

## Screenshots

| | | |
| --- | --- | --- |
| ![123 keyboard page](screenshots/keyboard_123_light.png)<br>**Numbers & structures** | ![f(x) keyboard page](screenshots/keyboard_fx_dark.png)<br>**Functions & calculus (dark)** | ![Formula search panel](screenshots/keyboard_search_light.png)<br>**Template & symbol search** |

## Usage

Put `MathKeyboardViewInsets` above the `Scaffold`. It shows the keyboard when a
`MathField` gets the focus, and moves the page up as the phone's keyboard does.

```dart
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(
    const MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: Center(child: MathField(keyboardType: MathKeyboardType.custom)),
        ),
      ),
    ),
  );
}
```

`MathKeyboardViewInsets` also takes:

- `layout`: other pages and keys. `MathKeyboardLayout.standard` is the default,
  and `MathKeyboardLayout.basic` is smaller.
- `recentFormulas`: LaTeX that the search offers.
- `preferences` and `onPreferencesChanged`: what the person chose in the
  keyboard's options, so that the app can keep it.
- `textLocales`, `showSearch`, `allowTextKeyboard` and `allowDeviceKeyboard`.

`MathKeyboardThemeData` is a `ThemeExtension` for the colors. To place a keyboard
yourself, use `MathKeyboard`.

## Custom keys

A key declares its face, what it does on each path, and its behavior:

```dart
MathKeyConfig(
  face: const TextFace('π'),
  action: const MathKeyCharacterAction('π'),
  semanticLabel: 'Pi',
)

MathKeyConfig(
  face: const LatexFace(r'\frac{\square}{\square}'),
  action: MathKeyFieldAction(
    onController: (controller) => controller.typeCharacter('/'),
    onInput: (input) => input.insertFraction(),
  ),
  semanticLabel: 'Fraction',
)

MathKeyConfig(
  face: const IconFace(Icons.keyboard_tab),
  action: MathKeyFieldAction(
    onController: (controller) => controller.smartTab(),
    onInput: (input) => input.tab(),
  ),
  behavior: MathKeyBehavior.tab,
  semanticLabel: 'Tab',
)
```

`MathKeyConfig.gap()`, `.shift()`, `.backspace()` and `.enter()` cover the
common structural keys.
