/// In system-keyboard mode Gboard types `\frac{`
/// character by character. The `{` committed the command buffer and then
/// fell through as a literal symbol in the new first slot, leaving a stray
/// `{` behind (and the next Backspace removed it instead of the structure).
/// A `{` that closes a command name whose structure has slots is the
/// LaTeX "open the first argument" gesture, so it is consumed.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/input/command_mode_controller.dart'
    show CommandModeController;
import 'package:flutter_test/flutter_test.dart';

/// Types [text] the way the input delegates do: command mode first, then the
/// normal smart-typing path for any character it does not consume.
void _type(CommandModeController mode, String text) {
  for (final ch in text.split('')) {
    if (!mode.handleCharacter(ch)) mode.editor.typeCharacter(ch);
  }
}

void main() {
  for (final entry in <String, String>{
    r'\frac{': r'\frac{}{}',
    r'\sqrt{': r'\sqrt{}',
    r'\text{': r'\text{}',
  }.entries) {
    test('typing ${entry.key} leaves no stray brace', () {
      final controller = MathEditingController();
      final mode = CommandModeController(controller);
      _type(mode, entry.key);
      check(controller.latex).equals(entry.value);
    });
  }

  test('the consumed brace is reported as handled', () {
    final controller = MathEditingController();
    final mode = CommandModeController(controller);
    _type(mode, r'\frac');
    check(mode.handleCharacter('{')).equals(true);
  });

  test('a brace after a leaf command is still not consumed', () {
    final controller = MathEditingController();
    final mode = CommandModeController(controller);
    _type(mode, r'\alpha');
    check(mode.handleCharacter('{')).equals(false);
  });

  test('a brace after an unknown command is not consumed', () {
    final controller = MathEditingController();
    final mode = CommandModeController(controller);
    _type(mode, r'\nosuchcommand');
    check(mode.handleCharacter('{')).equals(false);
  });

  test('backspace right after \\frac{ removes the empty structure', () {
    final controller = MathEditingController();
    final mode = CommandModeController(controller);
    _type(mode, r'\frac{');
    controller.smartBackspace();
    check(controller.latex).equals('');
  });
}
