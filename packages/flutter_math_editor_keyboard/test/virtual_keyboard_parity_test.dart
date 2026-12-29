import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart' show MathSelection;

import 'support/keyboard_pages.dart';

const Key _hardwareFieldKey = Key('hardware-field');
const Key _virtualFieldKey = Key('virtual-field');

/// The finder key now sits on a `KeyedSubtree`; the label lives on the
/// engine's single semantics node beneath it.
Finder _key(String label) => find.descendant(
  of: find.byWidgetPredicate(
    (widget) =>
        widget is KeyedSubtree &&
        widget.key is ValueKey<String> &&
        (widget.key as ValueKey<String>).value.startsWith('math-key-'),
  ),
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == label,
  ),
);

Future<void> _pumpKeyboard(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

/// Node ids differ between the two fields, so compare carets by slot indices.
String _caret(MathSelection selection) =>
    '${selection.isCollapsed}:'
    '${selection.base.slotPath.map((s) => s.slotIndex).join('.')}@${selection.base.offset}>'
    '${selection.extent.slotPath.map((s) => s.slotIndex).join('.')}@${selection.extent.offset}';

Future<void> _hardwareChar(WidgetTester tester, String character) async {
  await tester.sendKeyEvent(_logicalFor(character), character: character);
  await tester.pump();
}

Future<void> _hardwareShifted(
  WidgetTester tester,
  LogicalKeyboardKey key,
  String character,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key, character: character);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pump();
}

LogicalKeyboardKey _logicalFor(String character) {
  const chars = <String, LogicalKeyboardKey>{
    '0': LogicalKeyboardKey.digit0,
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    '9': LogicalKeyboardKey.digit9,
    'a': LogicalKeyboardKey.keyA,
    'b': LogicalKeyboardKey.keyB,
    'c': LogicalKeyboardKey.keyC,
    'd': LogicalKeyboardKey.keyD,
    'e': LogicalKeyboardKey.keyE,
    'f': LogicalKeyboardKey.keyF,
    'g': LogicalKeyboardKey.keyG,
    'h': LogicalKeyboardKey.keyH,
    'i': LogicalKeyboardKey.keyI,
    'j': LogicalKeyboardKey.keyJ,
    'k': LogicalKeyboardKey.keyK,
    'l': LogicalKeyboardKey.keyL,
    'm': LogicalKeyboardKey.keyM,
    'n': LogicalKeyboardKey.keyN,
    'o': LogicalKeyboardKey.keyO,
    'p': LogicalKeyboardKey.keyP,
    'q': LogicalKeyboardKey.keyQ,
    'r': LogicalKeyboardKey.keyR,
    's': LogicalKeyboardKey.keyS,
    't': LogicalKeyboardKey.keyT,
    'u': LogicalKeyboardKey.keyU,
    'v': LogicalKeyboardKey.keyV,
    'w': LogicalKeyboardKey.keyW,
    'x': LogicalKeyboardKey.keyX,
    'y': LogicalKeyboardKey.keyY,
    'z': LogicalKeyboardKey.keyZ,
    '\\': LogicalKeyboardKey.backslash,
    ' ': LogicalKeyboardKey.space,
    '/': LogicalKeyboardKey.slash,
    '-': LogicalKeyboardKey.minus,
    '=': LogicalKeyboardKey.equal,
    '.': LogicalKeyboardKey.period,
    '+': LogicalKeyboardKey.equal,
  };
  return chars[character] ?? LogicalKeyboardKey.keyA;
}

Widget _twoFields({
  required MathEditingController hardware,
  required MathEditingController virtual,
  required FocusNode hardwareFocus,
  required FocusNode virtualFocus,
}) {
  return MaterialApp(
    home: MathKeyboardViewInsets(
      child: Scaffold(
        body: Column(
          children: <Widget>[
            MathField(
              key: _hardwareFieldKey,
              controller: hardware,
              focusNode: hardwareFocus,
              keyboardType: MathKeyboardType.custom,
            ),
            MathField(
              key: _virtualFieldKey,
              controller: virtual,
              focusNode: virtualFocus,
              keyboardType: MathKeyboardType.custom,
            ),
          ],
        ),
      ),
    ),
  );
}

Widget _oneField({
  required MathEditingController controller,
  required FocusNode focusNode,
  ValueChanged<String>? onSubmitted,
}) {
  return MaterialApp(
    home: MathKeyboardViewInsets(
      child: Scaffold(
        body: MathField(
          key: _virtualFieldKey,
          controller: controller,
          focusNode: focusNode,
          keyboardType: MathKeyboardType.custom,
          onSubmitted: onSubmitted,
        ),
      ),
    ),
  );
}

void main() {
  group('virtual/hardware parity (original repro)', () {
    testWidgets('virtual ( 7 ) 8 matches hardware ( 7 ) 8', (tester) async {
      final hardware = MathEditingController();
      final virtual = MathEditingController();
      final hardwareFocus = FocusNode();
      final virtualFocus = FocusNode();
      await tester.pumpWidget(
        _twoFields(
          hardware: hardware,
          virtual: virtual,
          hardwareFocus: hardwareFocus,
          virtualFocus: virtualFocus,
        ),
      );

      hardwareFocus.requestFocus();
      await tester.pump();
      await _hardwareShifted(tester, LogicalKeyboardKey.digit9, '(');
      await _hardwareChar(tester, '7');
      await _hardwareShifted(tester, LogicalKeyboardKey.digit0, ')');
      await _hardwareChar(tester, '8');
      final hardwareLatex = hardware.latex;
      final hardwareCaret = _caret(hardware.selection);

      virtualFocus.requestFocus();
      await _pumpKeyboard(tester);
      for (final label in <String>[
        'Left parenthesis',
        '7',
        'Right parenthesis',
        '8',
      ]) {
        await tester.tap(_key(label));
        await tester.pump();
      }
      check(hardwareLatex).equals(r'\left(7\right)8');
      check(virtual.latex).equals(hardwareLatex);
      check(_caret(virtual.selection)).equals(hardwareCaret);
    });
  });

  group('command mode from virtual keys', () {
    testWidgets(r'virtual \ + letters enters command mode', (tester) async {
      final controller = MathEditingController(initialLatex: 'x');
      final focus = FocusNode();
      await tester.pumpWidget(
        _oneField(controller: controller, focusNode: focus),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);

      await showPage(tester, 'fx', settles: false);
      await tester.pump();
      // An open command brings the letters up by itself.
      await tester.tap(_key('Command'));
      await tester.pump();
      for (final letter in 'alpha'.split('')) {
        await tester.tap(_key(letter));
        await tester.pump();
      }
      // Enter commits the open buffer.
      await tester.tap(_key('Enter'));
      await tester.pump();
      check(controller.latex).equals(r'x\alpha');
    });

    testWidgets('Text key puts caret inside the new \\text{}', (tester) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        _oneField(controller: controller, focusNode: focus),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);

      await showPage(tester, 'abc', settles: false);
      await tester.pump();
      await tester.tap(_key('Text keyboard'));
      await tester.pump();

      check(controller.latex).equals(r'\text{}');
      check(controller.isInTextMode).isTrue;
      // The hosted math keyboard stays the only keyboard in
      // custom mode while the caret is in a text body.
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(MathKeyboard), findsOneWidget);
      final inputType =
          tester.testTextInput.setClientArgs!['inputType']
              as Map<String, dynamic>;
      check(inputType['name']).equals('TextInputType.none');
      check(tester.testTextInput.isVisible).equals(false);
    });
  });

  group('virtual Enter', () {
    testWidgets('virtual Enter matches hardware: commit consumes, next '
        'Enter submits', (tester) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      final submitted = <String>[];
      await tester.pumpWidget(
        _oneField(
          controller: controller,
          focusNode: focus,
          onSubmitted: submitted.add,
        ),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);

      // Open a full \alpha buffer with the hardware path (command mode works
      // there); an exact command commits to \alpha, not a fuzzy raw node.
      await _hardwareChar(tester, r'\');
      for (final letter in 'alpha'.split('')) {
        await _hardwareChar(tester, letter);
      }

      // Hardware Enter with an open buffer commits and is consumed; it must
      // NOT submit. Virtual Enter must behave identically.
      await tester.tap(_key('Enter'));
      await tester.pump();
      check(controller.latex).equals(r'\alpha');
      check(submitted).deepEquals(<String>[]);

      // A second Enter, now with no buffer, submits the committed LaTeX.
      await tester.tap(_key('Enter'));
      await tester.pump();
      check(submitted).deepEquals(<String>[r'\alpha']);
    });
  });

  group('slide replay', () {
    testWidgets('moving focus between fields does not replay the slide', (
      tester,
    ) async {
      final first = MathEditingController();
      final second = MathEditingController();
      final firstFocus = FocusNode();
      final secondFocus = FocusNode();
      await tester.pumpWidget(
        _twoFields(
          hardware: first,
          virtual: second,
          hardwareFocus: firstFocus,
          virtualFocus: secondFocus,
        ),
      );

      firstFocus.requestFocus();
      await _pumpKeyboard(tester);
      final before = tester.getTopLeft(find.byType(MathKeyboard)).dy;

      secondFocus.requestFocus();
      await tester.pump();
      final after = tester.getTopLeft(find.byType(MathKeyboard)).dy;
      check((after - before).abs()).isLessThan(1.0);
    });
  });

  group('keyboardType change while focused', () {
    testWidgets('custom -> system -> custom takes effect while focused', (
      tester,
    ) async {
      final controller = MathEditingController();
      final focus = FocusNode();
      var type = MathKeyboardType.custom;

      Widget build() => MaterialApp(
        home: MathKeyboardViewInsets(
          child: Scaffold(
            body: MathField(
              key: _virtualFieldKey,
              controller: controller,
              focusNode: focus,
              keyboardType: type,
            ),
          ),
        ),
      );

      await tester.pumpWidget(build());
      focus.requestFocus();
      await _pumpKeyboard(tester);
      expect(find.byType(MathKeyboard), findsOneWidget);

      type = MathKeyboardType.system;
      await tester.pumpWidget(build());
      await tester.pump();
      await tester.pump();
      // The keyboard stays mounted through the 200 ms exit.
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.byType(MathKeyboard), findsNothing);

      type = MathKeyboardType.custom;
      await tester.pumpWidget(build());
      await tester.pump();
      await tester.pump();
      expect(find.byType(MathKeyboard), findsOneWidget);
    });
  });

  group('keyboard sizing', () {
    testWidgets('keyboard is at most 40% of an 800px screen at 1x', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(400, 800)),
          child: _oneField(controller: controller, focusNode: focus),
        ),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);
      final height = tester.getSize(find.byType(MathKeyboard)).height;
      check(height <= 800 * 0.4).isTrue;
    });

    testWidgets('keyboard is at most 50% of a 640px screen at 2x and respects '
        'bottom padding', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(2),
            padding: EdgeInsets.only(bottom: 34),
          ),
          child: _oneField(controller: controller, focusNode: focus),
        ),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);
      final height = tester.getSize(find.byType(MathKeyboard)).height;
      check(height <= 640 * 0.5).isTrue;

      final enterBottom = tester.getBottomLeft(_key('Enter')).dy;
      check(enterBottom <= 640 - 34).isTrue;
      final fieldHeight = tester.getSize(find.byKey(_virtualFieldKey)).height;
      check(fieldHeight).isGreaterThan(0);
    });

    testWidgets('keys stay legible and tappable at 2x by scrolling the grid', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = MathEditingController();
      final focus = FocusNode();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            textScaler: TextScaler.linear(2),
            padding: EdgeInsets.only(bottom: 34),
          ),
          child: _oneField(controller: controller, focusNode: focus),
        ),
      );
      focus.requestFocus();
      await _pumpKeyboard(tester);

      // Keycaps scale with the text scaler instead of shrinking to fit.
      final keySize = tester.getSize(_key('7'));
      check(keySize.height >= 40).isTrue;

      // The header tab strip and the key grid are both scrollables,
      // so scope to the grid explicitly. The second grid row is off-screen at
      // 2x; a key from it must become tappable after scrolling. (`Command` is
      // now pinned in the tail and therefore always visible.)
      final grid = find.descendant(
        of: find.byKey(const ValueKey<String>('math-redesign-grid-capped')),
        matching: find.byType(Scrollable),
      );
      final offscreenKey = find.byKey(
        const ValueKey<String>('math-key-123.digit-4'),
      );
      await tester.scrollUntilVisible(offscreenKey, 48, scrollable: grid);
      await tester.pump();
      await tester.tap(offscreenKey);
      await tester.pump();
      check(controller.latex).contains('4');
      check(tester.takeException()).isNull;
    });
  });
}
