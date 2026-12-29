/// Visual guards: per-role fills in both schemes,
/// the active Shift state, press balloons, dim mirroring and hold-and-slide.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/editor_internals.dart';

import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Brightness, ColorScheme;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart';

const _seed = Color(0xFF6750A4);

MathKeyRoleStyles _styles(Brightness brightness) => MathKeyRoleStyles.resolve(
  palette: MathEditorPalette.fromColorScheme(
    ColorScheme.fromSeed(seedColor: _seed, brightness: brightness),
  ),
  brightness: brightness,
);

Color _fill(WidgetTester tester, String id) {
  final box = tester.widget<AnimatedContainer>(keyBox(key(id)).first);
  return (box.decoration! as BoxDecoration).color!;
}

Color? _alternateHighlightColor(WidgetTester tester, int index) {
  final containers = tester.widgetList<Container>(
    find.descendant(
      of: find.byKey(LayeredKeyboardWidgetKeys.alternateCell(index)),
      matching: find.byWidgetPredicate(
        (widget) => widget is Container && widget.decoration is BoxDecoration,
      ),
    ),
  );
  return (containers.first.decoration! as BoxDecoration).color;
}

void main() {
  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    testWidgets('${brightness.name} role fills match MathKeyRoleStyles', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester, brightness: brightness);
      final styles = _styles(brightness);
      check(
        _fill(tester, '123.x'),
        because: 'neutral fill in $brightness',
      ).equals(styles.neutral.fill);
      check(
        _fill(tester, '123.digit-7'),
        because: 'digit fill in $brightness',
      ).equals(styles.digit.fill);
      check(styles.digit.fill == styles.neutral.fill).isFalse;
      check(
        _fill(tester, '123.backspace'),
        because: 'function fill in $brightness',
      ).equals(styles.function.fill);
      check(
        _fill(tester, '123.enter'),
        because: 'primary fill in $brightness',
      ).equals(styles.primary.fill);
    });
  }

  testWidgets(
    'a tapped Shift shows the active fill, and off again after a letter',
    (tester) async {
      resetSurface(tester);
      await pumpRedesign(tester);
      tester
          .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
          .controller
          .switchLayer('abc');
      await tester.pump();
      await tester.tap(key('abc.shift'));
      await tester.pump();
      check(
        _fill(tester, 'abc.shift'),
        because: 'active Shift fill',
      ).equals(_styles(Brightness.light).active.fill);
      await tester.tap(key('abc.q'));
      await tester.pumpAndSettle();
      check(
        _fill(tester, 'abc.shift'),
        because: 'Shift is for one letter',
      ).equals(_styles(Brightness.light).function.fill);
    },
  );

  testWidgets('a press balloon appears on a text key but not an icon key', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);

    var gesture = await tester.startGesture(
      tester.getCenter(key('123.digit-7')),
    );
    await tester.pump();
    expect(find.byKey(LayeredKeyboardWidgetKeys.pressPopup), findsOneWidget);
    await gesture.up();
    await tester.pump();

    gesture = await tester.startGesture(tester.getCenter(key('123.backspace')));
    await tester.pump();
    expect(find.byKey(LayeredKeyboardWidgetKeys.pressPopup), findsNothing);
    await gesture.up();
    await tester.pump();
  });

  testWidgets(
    'hold-and-slide opens an alternate popup and moves its highlight',
    (tester) async {
      resetSurface(tester);
      final input = _FakeSink();
      await pumpRedesign(tester, input: input);
      final alternateKey = key('123.pi');
      await tester.ensureVisible(alternateKey);
      final gesture = await tester.startGesture(tester.getCenter(alternateKey));
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
        findsOneWidget,
      );

      await tester.pumpAndSettle();
      final initialHighlight = _alternateHighlightColor(tester, 0);
      check(
        initialHighlight,
        because: 'initially highlighted alternate',
      ).isNotNull;
      check(initialHighlight == const Color(0x00000000)).equals(false);
      check(_alternateHighlightColor(tester, 1))
          .equals(const Color(0x00000000));
      await gesture.moveTo(
        tester.getCenter(
          find.byKey(LayeredKeyboardWidgetKeys.alternateCell(1)),
        ),
      );
      await tester.pumpAndSettle();
      check(_alternateHighlightColor(tester, 0))
          .equals(const Color(0x00000000));
      check(
        _alternateHighlightColor(tester, 1),
        because: 'slide highlighted the second alternate with the visible fill',
      ).equals(initialHighlight);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
        findsNothing,
      );
    },
  );
}

/// Minimal sink that records calls, so the test can see the alternate dispatch.
final class _FakeSink extends MathKeyboardInput {
  _FakeSink() : controller = MathEditingController();

  @override
  final MathEditingController controller;
  final List<String> calls = <String>[];

  @override
  void backspace() => calls.add('backspace');
  @override
  void beginCommand() => calls.add('beginCommand');
  @override
  void insertFraction() => calls.add('insertFraction');
  @override
  void insertLatex(String latex, {bool cancelBuffer = true}) =>
      calls.add('insertLatex:$latex:$cancelBuffer');
  @override
  void insertRadical() => calls.add('insertRadical');
  @override
  void insertScript({required bool superscript}) =>
      calls.add('insertScript:$superscript');
  @override
  void insertSymbol(String symbol) => calls.add('insertSymbol:$symbol');
  @override
  void insertTextNode() => calls.add('insertTextNode');
  @override
  void move(TraversalDirection direction, {bool extend = false}) =>
      calls.add('move:$direction:$extend');
  @override
  void nextMatrixCell() => calls.add('nextMatrixCell');
  @override
  void previousMatrixCell() => calls.add('previousMatrixCell');
  @override
  void removeMatrixColumn() => calls.add('removeMatrixColumn');
  @override
  void removeMatrixRow() => calls.add('removeMatrixRow');
  @override
  void submit() => calls.add('submit');
  @override
  void tab() => calls.add('tab');
  @override
  void typeCharacter(String character) => calls.add('typeCharacter:$character');
}
