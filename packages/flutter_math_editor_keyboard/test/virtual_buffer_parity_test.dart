/// Every virtual navigation and structure
/// key must commit or cancel an open `\command` buffer exactly like the
/// equivalent hardware key.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'package:math_editor_core/editor_internals.dart';

import 'support/keyboard_pages.dart';

const Key _hardwareKey = Key('buf-parity-hardware');
const Key _virtualKey = Key('buf-parity-virtual');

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

/// Opens a real `\alp` buffer with hardware keys on the focused field.
Future<void> _openBuffer(WidgetTester tester) async {
  for (final entry in <(LogicalKeyboardKey, String)>[
    (LogicalKeyboardKey.backslash, r'\'),
    (LogicalKeyboardKey.keyA, 'a'),
    (LogicalKeyboardKey.keyL, 'l'),
    (LogicalKeyboardKey.keyP, 'p'),
  ]) {
    await tester.sendKeyEvent(entry.$1, character: entry.$2);
    await tester.pump();
  }
}

typedef _Driver = Future<void> Function(WidgetTester tester);

_Driver _control(
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
}) => (tester) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
};

_Driver _chars(String sequence) => (tester) async {
  for (final character in sequence.split('')) {
    await tester.sendKeyEvent(_keyOf(character), character: character);
    await tester.pump();
  }
};

LogicalKeyboardKey _keyOf(String character) {
  const map = <String, LogicalKeyboardKey>{
    '/': LogicalKeyboardKey.slash,
    '^': LogicalKeyboardKey.digit6,
    '_': LogicalKeyboardKey.minus,
    '\\': LogicalKeyboardKey.backslash,
    'r': LogicalKeyboardKey.keyR,
    's': LogicalKeyboardKey.keyS,
    'i': LogicalKeyboardKey.keyI,
    'n': LogicalKeyboardKey.keyN,
    'a': LogicalKeyboardKey.keyA,
    'l': LogicalKeyboardKey.keyL,
    'p': LogicalKeyboardKey.keyP,
    'h': LogicalKeyboardKey.keyH,
  };
  return map[character] ?? LogicalKeyboardKey.keyA;
}

Future<void> _left(WidgetTester t) => _control(LogicalKeyboardKey.arrowLeft)(t);
Future<void> _right(WidgetTester t) =>
    _control(LogicalKeyboardKey.arrowRight)(t);
Future<void> _up(WidgetTester t) => _control(LogicalKeyboardKey.arrowUp)(t);
Future<void> _down(WidgetTester t) => _control(LogicalKeyboardKey.arrowDown)(t);
Future<void> _tab(WidgetTester t) => _control(LogicalKeyboardKey.tab)(t);
// The virtual Fraction key is the `/` key, so the hardware reference is
// the smart `/` character (which commits an open buffer first).
Future<void> _fraction(WidgetTester t) => _chars('/')(t);
Future<void> _sqrt(WidgetTester t) => _chars(r'\sqrt ')(t);
Future<void> _power(WidgetTester t) => _chars('^')(t);
Future<void> _subscript(WidgetTester t) => _chars('_')(t);
Future<void> _command(WidgetTester t) => _chars(r'\')(t);
Future<void> _text(WidgetTester t) => _chars(r'\text ')(t);
Future<void> _sine(WidgetTester t) => _chars(r'\sin ')(t);
Future<void> _alpha(WidgetTester t) => _chars(r'\alpha ')(t);
Future<void> _paste(WidgetTester t) => _control(
  LogicalKeyboardKey.keyV,
  modifier: LogicalKeyboardKey.controlLeft,
)(t);

class _Case {
  const _Case(
    this.label,
    this.driver, {
    this.tab = '123',
    this.pasteLatex,
    this.alternateOf,
  });

  final String label;
  final _Driver driver;
  final String tab;
  final String? pasteLatex;

  /// Stable `math-key-<id>` of the key whose popup holds this label.
  final String? alternateOf;
}

List<_Case> _cases() => const <_Case>[
  _Case('Left arrow', _left),
  _Case('Right arrow', _right),
  _Case('Up arrow', _up),
  _Case('Down arrow', _down),
  _Case('Tab, long-press for Previous cell, Next cell', _tab, tab: 'fx'),
  _Case('Fraction', _fraction),
  _Case('Square root, long-press for Nth root', _sqrt),
  _Case('Power, long-press for Subscript', _power),
  _Case('Subscript', _subscript, alternateOf: '123.power'),
  _Case('Command', _command, tab: 'fx'),
  _Case('Text keyboard', _text),
  _Case('Sine', _sine, tab: 'fx'),
  _Case('alpha', _alpha, tab: 'greek'),
  // The Sum key inserts empty bounds, so the reference pastes the same
  // empty template (both leave an open buffer untouched).
  _Case(
    'Sum, long-press for Mean, Median, Standard deviation',
    _paste,
    tab: 'fx',
    pasteLatex: r'\sum_{}^{}',
  ),
];

void main() {
  for (final keyCase in _cases()) {
    testWidgets('virtual "${keyCase.label}" from an open buffer matches '
        'hardware', (tester) async {
      final hardware = MathEditingController();
      final virtual = MathEditingController();
      final hardwareFocus = FocusNode();
      final virtualFocus = FocusNode();
      addTearDown(hardwareFocus.dispose);
      addTearDown(virtualFocus.dispose);
      addTearDown(hardware.dispose);
      addTearDown(virtual.dispose);
      final clipboard = InMemoryMathClipboard(initialText: keyCase.pasteLatex);

      await tester.pumpWidget(
        MaterialApp(
          home: MathKeyboardViewInsets(
            child: Scaffold(
              body: Column(
                children: <Widget>[
                  SizedBox(
                    height: 80,
                    child: MathField(
                      key: _hardwareKey,
                      controller: hardware,
                      focusNode: hardwareFocus,
                      clipboard: clipboard,
                      keyboardType: MathKeyboardType.custom,
                    ),
                  ),
                  SizedBox(
                    height: 80,
                    child: MathField(
                      key: _virtualKey,
                      controller: virtual,
                      focusNode: virtualFocus,
                      keyboardType: MathKeyboardType.custom,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      hardwareFocus.requestFocus();
      await tester.pump();
      await _openBuffer(tester);
      check(findCommandBuffer(hardware.value)?.buffer).equals('alp');
      await keyCase.driver(tester);
      await tester.pump();
      final hardwareLatex = hardware.latex;
      final hardwareBuffer = findCommandBuffer(hardware.value)?.buffer;

      virtualFocus.requestFocus();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      await _openBuffer(tester);
      check(findCommandBuffer(virtual.value)?.buffer).equals('alp');
      // An open command shows the letters by itself, so always pick the page.
      await showPage(tester, keyCase.tab, settles: false);
      await tester.pump();
      if (keyCase.alternateOf case final id?) {
        final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(ValueKey<String>('math-key-$id'))),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await gesture.moveTo(
          tester.getCenter(
            find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0)),
          ),
        );
        await tester.pump();
        await gesture.up();
        await tester.pump();
      } else {
        await tester.tap(_key(keyCase.label));
        await tester.pump();
      }

      check(
        virtual.latex,
        because: '${keyCase.label} latex',
      ).equals(hardwareLatex);
      check(
        findCommandBuffer(virtual.value)?.buffer,
        because: '${keyCase.label} open buffer',
      ).equals(hardwareBuffer);
    });
  }
}
