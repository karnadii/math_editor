/// Hardware parity for the two new 123-tab keys, `<` and `>`.
///
/// The hardware path for these characters is `SmartInput.applyCharacter`,
/// which has no rule for them: a hardware `<` inserts a plain `<` symbol (it
/// does NOT produce `\le`). The virtual keys therefore call `typeCharacter`
/// and carry `character: '<'`/`'>'`, exactly like the other printable keys.
/// This test drives a real hardware key event and a real virtual key tap from
/// the same start states and compares LaTeX and caret.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

const Key _hardwareKey = Key('parity-hardware');
const Key _virtualKey = Key('parity-virtual');

enum _Start { empty, afterAtom, selection }

/// The finder key sits on a `KeyedSubtree`; the spoken label lives on the
/// engine's single semantics node beneath it.
void _setup(MathEditingController controller, _Start start) {
  switch (start) {
    case _Start.empty:
      return;
    case _Start.afterAtom:
      controller.latex = 'a';
    case _Start.selection:
      controller.latex = 'ab';
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      );
  }
}

Widget _app({
  required MathEditingController hardware,
  required MathEditingController virtual,
  required FocusNode hardwareFocus,
  required FocusNode virtualFocus,
}) => MaterialApp(
  home: MathKeyboardViewInsets(
    layout: redesignedStandardLayout,
    child: Scaffold(
      body: Column(
        children: <Widget>[
          MathField(
            key: _hardwareKey,
            controller: hardware,
            focusNode: hardwareFocus,
            keyboardType: MathKeyboardType.custom,
          ),
          MathField(
            key: _virtualKey,
            controller: virtual,
            focusNode: virtualFocus,
            keyboardType: MathKeyboardType.custom,
          ),
        ],
      ),
    ),
  ),
);

/// Node ids differ between fields; compare carets by slot index and offset.
String _caret(MathSelection selection) =>
    '${selection.isCollapsed}:'
    '${selection.base.slotPath.map((s) => s.slotIndex).join('.')}@${selection.base.offset}>'
    '${selection.extent.slotPath.map((s) => s.slotIndex).join('.')}@${selection.extent.offset}';

Future<void> _checkCase(
  WidgetTester tester, {
  required String character,
  required LogicalKeyboardKey logical,
  required _Start start,
}) async {
  final hardware = MathEditingController();
  final virtual = MathEditingController();
  final hardwareFocus = FocusNode();
  final virtualFocus = FocusNode();
  _setup(hardware, start);
  _setup(virtual, start);
  addTearDown(() {
    hardwareFocus.dispose();
    virtualFocus.dispose();
  });

  await tester.pumpWidget(
    _app(
      hardware: hardware,
      virtual: virtual,
      hardwareFocus: hardwareFocus,
      virtualFocus: virtualFocus,
    ),
  );

  hardwareFocus.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(logical, character: character);
  await tester.pump();
  final hardwareLatex = hardware.latex;
  final hardwareCaret = _caret(hardware.selection);

  virtualFocus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
  // `<` and `>` are the first long-press choices of the `=` key.
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey<String>('math-key-123.equals'))),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await gesture.moveTo(
    tester.getCenter(
      find.byKey(
        LayeredKeyboardWidgetKeys.alternateCell(character == '<' ? 0 : 1),
      ),
    ),
  );
  await tester.pump();
  await gesture.up();
  await tester.pump();

  check(
    virtual.latex,
    because: 'virtual "$character" LaTeX from $start',
  ).equals(hardwareLatex);
  check(
    _caret(virtual.selection),
    because: 'virtual "$character" caret from $start',
  ).equals(hardwareCaret);
}

void main() {
  testWidgets('hardware < and > insert plain symbols, not \\le / \\ge', (
    tester,
  ) async {
    final controller = MathEditingController();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    // flutter_test cannot synthesize a `less`/`greater` logical event on the
    // default Android platform; use the US-layout comma/period key with the
    // shifted `<`/`>` character, which is what the hardware path actually sees.
    await tester.sendKeyEvent(LogicalKeyboardKey.comma, character: '<');
    await tester.pump();
    check(controller.latex).equals('<');
    await tester.sendKeyEvent(LogicalKeyboardKey.period, character: '>');
    await tester.pump();
    check(controller.latex).equals('<>');
  });

  for (final (:character, :logical)
      in const <({String character, LogicalKeyboardKey logical})>[
        (character: '<', logical: LogicalKeyboardKey.comma),
        (character: '>', logical: LogicalKeyboardKey.period),
      ]) {
    testWidgets('virtual "$character" matches its hardware key', (
      tester,
    ) async {
      for (final start in _Start.values) {
        await _checkCase(
          tester,
          character: character,
          logical: logical,
          start: start,
        );
      }
    });
  }
}
