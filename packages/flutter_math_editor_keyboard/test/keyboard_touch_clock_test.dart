/// Two quick taps on a phone that is too busy to hear them in time.
///
/// Every touch here says when it happened, as it does on a device, so nothing
/// depends on how fast the test itself runs.
library;

import 'dart:io' show sleep;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/keyboard_touch_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

import 'support/keyboard_pages.dart' show showPage;
import 'support/timed_touch.dart' show touchAt;

/// Longer than two taps may be apart, to be sure it counts.
const Duration _busy = Duration(milliseconds: 400);

Finder _math(String id) => find.byKey(ValueKey<String>('math-key-$id'));
Finder _text(String id) => find.byKey(ValueKey<String>('math-text-key-$id'));

/// Pumps a while. The caret blinks, so the tree never settles.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The regular keyboard after an x in a field.
Future<MathEditingController> _openText(WidgetTester tester) async {
  final controller = MathEditingController(initialLatex: 'x');
  addTearDown(controller.dispose);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        textLocales: const <Locale>[Locale('en')],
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
  await _settle(tester);
  await tester.tap(_math('123.text'));
  await _settle(tester);
  return controller;
}

void main() {
  group('double tap on Shift of the math letters', () {
    Future<MathEditingController> open(WidgetTester tester) async {
      final controller = MathEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathKeyboard(controller: controller)),
        ),
      );
      await showPage(tester, 'abc', settles: false);
      await tester.pumpAndSettle();
      return controller;
    }

    testWidgets('locks capitals when the second tap is heard late', (
      tester,
    ) async {
      final controller = await open(tester);
      await touchAt(tester, _math('abc.shift'), at: 5000);
      sleep(_busy);
      await touchAt(tester, _math('abc.shift'), at: 5150);
      await touchAt(tester, _math('abc.q'), at: 6000);
      await touchAt(tester, _math('abc.w'), at: 7000);
      check(controller.latex).equals('QW');
    });

    testWidgets('does not lock them when two slow taps are heard at once', (
      tester,
    ) async {
      final controller = await open(tester);
      await touchAt(tester, _math('abc.shift'), at: 5000);
      await touchAt(tester, _math('abc.shift'), at: 5900);
      await touchAt(tester, _math('abc.q'), at: 7000);
      check(controller.latex).equals('q');
    });
  });

  group('the regular keyboard', () {
    testWidgets('locks capitals when the second tap is heard late', (
      tester,
    ) async {
      final controller = await _openText(tester);
      await touchAt(tester, _text('shift'), at: 5000);
      sleep(_busy);
      await touchAt(tester, _text('shift'), at: 5150);
      await touchAt(tester, _text('a'), at: 6000);
      await touchAt(tester, _text('b'), at: 7000);
      check(controller.latex).equals(r'x\text{AB}');
    });

    testWidgets('does not lock them when two slow taps are heard at once', (
      tester,
    ) async {
      final controller = await _openText(tester);
      await touchAt(tester, _text('shift'), at: 5000);
      await touchAt(tester, _text('shift'), at: 5900);
      await touchAt(tester, _text('a'), at: 7000);
      check(controller.latex).equals(r'x\text{a}');
    });

    testWidgets('ends the sentence when the second space is heard late', (
      tester,
    ) async {
      final controller = await _openText(tester);
      await touchAt(tester, _text('a'), at: 5000);
      await touchAt(tester, _text('space'), at: 5500);
      sleep(_busy);
      await touchAt(tester, _text('space'), at: 5650);
      check(controller.latex).equals(r'x\text{a.\ }');
    });

    testWidgets('keeps two spaces that were typed slowly', (tester) async {
      final controller = await _openText(tester);
      await touchAt(tester, _text('a'), at: 5000);
      await touchAt(tester, _text('space'), at: 5500);
      await touchAt(tester, _text('space'), at: 7000);
      check(controller.latex).equals(r'x\text{a\ \ }');
    });
  });

  group('KeyTouchClock', () {
    PointerDownEvent down(int at) =>
        PointerDownEvent(timeStamp: Duration(milliseconds: at));

    test('two touches are as far apart as they happened', () {
      final clock = KeyTouchClock()..follow(down(5000));
      final first = clock.now();
      sleep(const Duration(milliseconds: 20));
      clock.follow(down(5150));
      check(clock.now().difference(first))
          .equals(const Duration(milliseconds: 150));
    });

    test('it goes on by itself once a touch is handled', () async {
      final clock = KeyTouchClock()..follow(down(5000));
      final touch = clock.now();
      check(clock.now()).equals(touch);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final later = clock.now();
      check(later.isAfter(touch)).isTrue;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      check(clock.now().isAfter(later)).isTrue;
    });

    test('a touch without a time happens as it arrives', () {
      final clock = KeyTouchClock()..follow(down(5000));
      final touch = clock.now();
      sleep(const Duration(milliseconds: 5));
      clock.follow(const PointerUpEvent());
      check(clock.now().isAfter(touch)).isTrue;
    });

    test('a touch that counts from another start is not in the past', () {
      final clock = KeyTouchClock()..follow(down(500000));
      final touch = clock.now();
      sleep(const Duration(milliseconds: 5));
      clock.follow(down(40));
      check(clock.now().isAfter(touch)).isTrue;
    });
  });
}
