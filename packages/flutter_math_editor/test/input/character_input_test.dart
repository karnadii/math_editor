/// Layout-independent printable input through `KeyEvent.character`.
///
/// The tests drive a focused `MathField` with real key events whose `character`
/// is the grapheme a German (QWERTZ) or AZERTY keyboard produces. No controller
/// method is called to perform the action under test.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart' show SymbolNode;
import 'package:flutter_math_editor/src/input/math_shortcuts.dart';

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  // Desktop hardware input is the path under test. Match the repo's pattern
  // of setting the override inside the test body with an addTearDown reset.
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focus),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _type(
  WidgetTester tester,
  LogicalKeyboardKey key,
  String character, {
  bool shift = false,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
}

void main() {
  test('default shortcut map has no hard-coded printable bindings', () {
    final shortcuts = mathShortcuts();
    bool hasActivator(LogicalKeyboardKey trigger, {bool shift = false}) =>
        shortcuts.keys.any(
          (activator) =>
              activator is SingleActivator &&
              activator.trigger == trigger &&
              !activator.control &&
              !activator.meta &&
              !activator.alt &&
              activator.shift == shift,
        );
    for (final key in <LogicalKeyboardKey>[
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyQ,
      LogicalKeyboardKey.keyY,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.slash,
    ]) {
      check(hasActivator(key)).isFalse;
      check(hasActivator(key, shift: true)).isFalse;
    }
  });

  testWidgets('German QWERTZ key events insert the layout character', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    // On QWERTZ the US Y/Z positions are swapped.
    await _type(tester, LogicalKeyboardKey.keyY, 'z');
    await _type(tester, LogicalKeyboardKey.keyZ, 'y');
    check(controller.latex).equals('zy');
  });

  testWidgets('AZERTY key events insert the layout character', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, LogicalKeyboardKey.keyQ, 'a');
    await _type(tester, LogicalKeyboardKey.keyA, 'q');
    await _type(tester, LogicalKeyboardKey.keyW, 'z');
    await _type(tester, LogicalKeyboardKey.keyZ, 'w');
    check(controller.latex).equals('aqzw');
  });

  testWidgets('shift follows the layout, not a US shift map', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    // AZERTY: Shift + the US Q position produces uppercase A, not Q. A US
    // shift map would have inserted `Q` here.
    await _type(tester, LogicalKeyboardKey.keyQ, 'A', shift: true);
    check(controller.latex).equals('A');
  });

  testWidgets('a composed grapheme from a real key event is inserted once', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    // A dead accent key produces no character on its own.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.quote, character: '');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.quote);
    await tester.pump();
    check(controller.document.root.isEmpty).isTrue;

    // The letter completes the composition; the engine reports the composed
    // grapheme as the event's character.
    await tester.sendKeyEvent(LogicalKeyboardKey.keyE, character: 'é');
    await tester.pump();
    check(controller.document.root.length).equals(1);
    check(controller.document.root.children.single).isA<SymbolNode>();
    check((controller.document.root.children.single as SymbolNode).value)
        .equals('é');
  });

  testWidgets('AltGr (Ctrl+Alt) characters are inserted', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    // On Windows AltGr is reported as Ctrl+Alt; its grapheme must not be
    // swallowed as a Shortcuts chord.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '€');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    check(controller.document.root.length).equals(1);
    check((controller.document.root.children.single as SymbolNode).value)
        .equals('€');
  });
}
