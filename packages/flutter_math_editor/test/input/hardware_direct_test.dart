import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show TextEditingValue, TextRange, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/input/command_mode_controller.dart'
    show CommandModeController;
import 'package:flutter_math_editor/src/input/text_input_bridge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathConstructPolicy, MathPosition, MathSelection, SymbolNode, TextNode;

TextEditingValue _value(String text, {TextRange composing = TextRange.empty}) =>
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: composing,
    );

/// A bridge wired to inline command mode, counting mirror resyncs.
({MathTextInputBridge bridge, int Function() resyncs}) _commandBridge(
  MathEditingController controller,
) {
  final mode = CommandModeController(controller);
  var resyncs = 0;
  final bridge = MathTextInputBridge(
    controller: controller,
    onCommittedCharacter: mode.handleCharacter,
    onMirrorResync: () => resyncs++,
  );
  return (bridge: bridge, resyncs: () => resyncs);
}

void _typeHardware(MathTextInputBridge bridge, String text) {
  for (final grapheme in text.split('')) {
    bridge.insertCharacterFromKey(grapheme);
  }
}

void main() {
  group('hardware keys insert directly in math mode (C2a)', () {
    test('plain characters insert at the caret', () {
      final controller = MathEditingController(initialLatex: 'ab');
      final bridge = MathTextInputBridge(controller: controller);
      controller.selection = MathSelection.collapsed(MathPosition(offset: 1));

      bridge.insertCharacterFromKey('x');
      check(controller.latex).equals('axb');
    });

    test(r'command mode: \alpha<space> commits one symbol', () {
      final controller = MathEditingController();
      final (:bridge, :resyncs) = _commandBridge(controller);

      _typeHardware(bridge, r'\alpha ');
      check(controller.latex).equals(r'\alpha');
      // The consumed `\` and the buffered letters produced no controller
      // change, so each one still re-pushed the (unchanged) mirror.
      check(resyncs() > 0).isTrue;
    });

    test(r'command mode: \frac{ consumes the brace', () {
      final controller = MathEditingController();
      final bridge = _commandBridge(controller).bridge;

      _typeHardware(bridge, r'\frac{');
      check(controller.latex).equals(r'\frac{}{}');
    });

    test('command mode disabled: letters still insert literally', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(
        controller: controller,
        onCommittedCharacter: (_) => false,
      );

      _typeHardware(bridge, 'ab');
      check(controller.latex).equals('ab');
    });

    test('dead-key results insert as one symbol (NFC and NFD)', () {
      for (final character in <String>['é', 'e\u0301']) {
        final controller = MathEditingController();
        final bridge = MathTextInputBridge(controller: controller);

        bridge.insertCharacterFromKey(character);
        check(controller.document.root.length).equals(1);
        final node = controller.document.root.children.single;
        check(node).isA<SymbolNode>();
        check((node as SymbolNode).value).equals(character);
      }
    });

    test('Space outside command mode is ignored, then typing resumes', () {
      final controller = MathEditingController();
      final bridge = MathTextInputBridge(controller: controller);

      bridge.insertCharacterFromKey(' ');
      check(controller.latex).isEmpty;

      bridge.insertCharacterFromKey('x');
      check(controller.latex).equals('x');
    });

    test('multi-grapheme fallback keeps the policy', () {
      final controller = MathEditingController(
        constructPolicy: MathConstructPolicy.calculator,
      );
      final bridge = MathTextInputBridge(controller: controller);

      // One key value carrying two graphemes takes the literal path: the
      // accented grapheme would need a text node, which the calculator
      // policy forbids, so only `x` lands.
      bridge.insertCharacterFromKey('éx');
      check(controller.latex).equals('x');
      check(controller.document.root.children.whereType<TextNode>()).isEmpty;
    });
  });

  group('hardware key after a platform composing preview', () {
    test('clears composing and re-baselines the next platform delta', () {
      final controller = MathEditingController();
      final (:bridge, :resyncs) = _commandBridge(controller);

      bridge.updateEditingValue(
        _value('n', composing: const TextRange(start: 0, end: 1)),
      );
      check(controller.latex).isEmpty;
      check(bridge.composing).equals(const TextRange(start: 0, end: 1));

      bridge.insertCharacterFromKey('x');
      check(controller.latex).equals('x');
      check(bridge.composing).equals(TextRange.empty);
      check(resyncs()).equals(1);

      // The platform now sends the authoritative mirror plus its own new
      // character; the delta against the re-baselined `x` inserts only
      // `y` (a stale baseline would re-insert `xy`).
      bridge.updateEditingValue(_value('xy'));
      check(controller.latex).equals('xy');
    });

    test('a no-op key keeps baseline and composing consistent', () {
      final controller = MathEditingController();
      final (:bridge, :resyncs) = _commandBridge(controller);

      bridge.updateEditingValue(
        _value('n', composing: const TextRange(start: 0, end: 1)),
      );
      // Ignored Space in math mode: no controller change, but the preview
      // is superseded and the platform mirror is re-pushed.
      bridge.insertCharacterFromKey(' ');
      check(controller.latex).isEmpty;
      check(bridge.composing).equals(TextRange.empty);
      check(resyncs()).equals(1);

      bridge.updateEditingValue(_value('y'));
      check(controller.latex).equals('y');
    });

    test('a consumed backslash re-pushes the unchanged mirror', () {
      final controller = MathEditingController();
      final (:bridge, :resyncs) = _commandBridge(controller);

      bridge.insertCharacterFromKey(r'\');
      // Opening the buffer is the consumed key: the mirror is re-pushed
      // even though no symbol was committed, and the following letters
      // land in that same buffer (nothing was inserted twice).
      check(resyncs()).equals(1);
      _typeHardware(bridge, 'alpha ');
      check(controller.latex).equals(r'\alpha');
    });
  });
}
