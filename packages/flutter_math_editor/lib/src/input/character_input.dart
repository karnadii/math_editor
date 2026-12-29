/// Layout-independent printable-key handling for the math field.
///
/// Flutter derives [KeyEvent.character] from the active OS keyboard layout,
/// its modifiers and any dead-key state, so it is the only correct source of a
/// printable grapheme. `Shortcuts` matches on `LogicalKeyboardKey` instead,
/// which bakes in a US layout and swallows letters before a desktop IME can
/// compose them. This helper reads [KeyEvent.character] from the field's
/// `Focus.onKeyEvent` and leaves every other key to the `Shortcuts` pipeline.
library;

import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, KeyRepeatEvent;
import 'package:flutter/widgets.dart' show KeyEventResult;

/// Handles one [event] as printable input.
///
/// Calls [onCharacter] once for a key-down or key-repeat event that produced a
/// printable grapheme, then returns [KeyEventResult.handled]. Control keys
/// (Tab, Enter, arrows), command/Alt chords, dead keys with no committed
/// character and all key-up events return [KeyEventResult.ignored] so the
/// surrounding `Shortcuts`/`Actions` pipeline can handle them.
KeyEventResult handlePrintableCharacterKey(
  KeyEvent event, {
  required void Function(String character) onCharacter,
}) {
  if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
    return KeyEventResult.ignored;
  }
  // A command chord is a `Shortcuts` binding even when the test framework
  // reports a plain character for the logical key (e.g. Ctrl+A -> 'a').
  final keyboard = HardwareKeyboard.instance;
  // AltGr is reported as Ctrl+Alt on Windows; its grapheme must still reach
  // the editor. Only plain Ctrl (a Shortcuts chord), plain Alt and Cmd are
  // excluded.
  if ((keyboard.isControlPressed && !keyboard.isAltPressed) ||
      keyboard.isMetaPressed ||
      (keyboard.isAltPressed && !keyboard.isControlPressed)) {
    return KeyEventResult.ignored;
  }
  final character = event.character;
  if (character == null || character.isEmpty || !_isPrintable(character)) {
    return KeyEventResult.ignored;
  }
  onCharacter(character);
  return KeyEventResult.handled;
}

/// Whether [character] contains only printable scalar values.
///
/// Tab, Enter and Backspace arrive with control characters in [character];
/// they belong to `Shortcuts`, not to printable insertion.
bool _isPrintable(String character) {
  for (final rune in character.runes) {
    if (rune < 0x20 || rune == 0x7F) return false;
  }
  return true;
}
