/// Keyboard accessibility landmarks and focus.
///
/// Pins the behavioural contract at the MathKeyboard layer: header and
/// key-area regions, reading-order Tab traversal with no wrap at the
/// edges, directional arrow focus, and Enter/Space activation of the
/// focused key (engine key handler). The hosting field's caret/IME
/// shortcuts stay covered by the hardware keyboard suites.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardKey;
import 'package:material_ui/material_ui.dart';

Widget _keyboard(MathEditingController controller) => MaterialApp(
  home: Scaffold(body: MathKeyboard(controller: controller)),
);

/// A key by its semantics label, mirroring math_keyboard_test's finder.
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

Element _keyElement(WidgetTester tester, String label) {
  final semanticsElement = tester.element(_key(label).first);
  Element? found;
  semanticsElement.visitAncestorElements((ancestor) {
    if (ancestor.widget is LayeredKeyboardKey) {
      found = ancestor;
      return false;
    }
    return true;
  });
  return found ?? semanticsElement;
}

/// The engine key's focus node inside [element]'s subtree.
FocusNode _keyFocusNode(Element element) {
  FocusNode? found;
  void visit(Element child) {
    if (found != null) return;
    if (child.widget is Focus) {
      // Focus.of() on the Focus element itself resolves to the enclosing
      // scope; query from a deep descendant instead.
      var leaf = child;
      while (true) {
        Element? first;
        leaf.visitChildren((grandchild) => first ??= grandchild);
        if (first == null) break;
        leaf = first!;
      }
      found = Focus.of(leaf);
      return;
    }
    child.visitChildren(visit);
  }

  visit(element);
  return found!;
}

/// Whether a target of the bar above the keys has the focus.
bool _isHeaderFocused() {
  var isInHeader = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((element) {
    isInHeader =
        element.widget.key ==
        const ValueKey<String>('math-redesign-header-capped');
    return !isInHeader;
  });
  return isInHeader;
}

/// The standard layout opens on 123; letter tests switch to abc first.
Future<void> _switchToLetters(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Show letters').first);
  await tester.pumpAndSettle();
}

Future<void> _focusKey(WidgetTester tester, String label) async {
  _keyFocusNode(_keyElement(tester, label)).requestFocus();
  await tester.pump();
}

bool _isFocused(WidgetTester tester, String label) =>
    _keyFocusNode(_keyElement(tester, label)).hasFocus;

void main() {
  testWidgets('header and key area are labelled regions', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    final regions = tester
        .widgetList<Semantics>(
          find.byWidgetPredicate(
            (widget) =>
                widget is Semantics &&
                widget.properties.role != null &&
                widget.properties.role.toString().contains('region'),
          ),
        )
        .toList();
    check(regions.length).equals(2);
    check(regions[0].properties.label).equals('Keyboard tools');
    // The standard layout opens on its first tab (123).
    check(regions[1].properties.label).equals('Numbers and operators keys');
  });

  testWidgets('arrow keys move focus directionally between keys', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    await _switchToLetters(tester);

    await _focusKey(tester, 'q');
    check(_isFocused(tester, 'q')).isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    check(_isFocused(tester, 'w')).isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    check(_isFocused(tester, 'e')).isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    // Row 2 starts after an edge gap, so the exact nearest key is a
    // geometry detail; assert the move landed on row 2.
    check(['a', 's', 'd', 'f', 'g'].any((label) => _isFocused(tester, label)))
        .isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    check(['q', 'w', 'e', 'r', 't'].any((label) => _isFocused(tester, label)))
        .isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
  });

  testWidgets('Tab traverses in reading order and does not wrap', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    await _switchToLetters(tester);

    await _focusKey(tester, 'q');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    check(_isFocused(tester, 'w')).isTrue;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    check(_isFocused(tester, 'q')).isTrue;

    // Tab at the last key must not wrap back to the first key.
    final keys = tester.elementList(find.byType(LayeredKeyboardKey)).toList();
    _keyFocusNode(keys.last).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    check(_isFocused(tester, 'q')).isFalse;
  });

  // Traversal must cross header <-> keys in both
  // directions; the engine's inner group alone cycles keys forever.
  testWidgets('Tab order crosses from header tabs into the keys', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    // Tab from no focus walks header targets first, then reaches a key
    // on the opening 123 layer within a bounded number of presses.
    var reachedKey = false;
    for (var i = 0; i < 16 && !reachedKey; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reachedKey = _isFocused(tester, '7');
    }
    check(reachedKey).isTrue;
  });

  testWidgets('Shift+Tab walks back across the header boundary', (
    tester,
  ) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));

    await _focusKey(tester, '7');
    check(_isFocused(tester, '7')).isTrue;

    // Repeated Shift+Tab must eventually land on a header target
    // (the search or a utility), proving backward crossing header <-> keys.
    var crossed = false;
    for (var i = 0; i < 24 && !crossed; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      crossed = _isHeaderFocused();
    }
    check(crossed).isTrue;
    check(_isFocused(tester, '7')).isFalse;
  });

  // Forward Tab at the keyboard edge must reach
  // the next focusable OUTSIDE the keyboard, not unfocus into the
  // engine's private scope.
  testWidgets('Tab at the last key exits to the next outside focusable', (
    tester,
  ) async {
    final controller = MathEditingController();
    final after = FocusNode(debugLabel: 'after-keyboard');
    addTearDown(after.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Expanded(child: MathKeyboard(controller: controller)),
              Focus(
                focusNode: after,
                child: const SizedBox(height: 40, width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    final keys = tester.elementList(find.byType(LayeredKeyboardKey)).toList();
    _keyFocusNode(keys.last).requestFocus();
    await tester.pump();
    check(_keyFocusNode(keys.last).hasFocus).isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    check(after.hasFocus).isTrue;
  });

  // Backward edge exit is symmetric — Shift+Tab at the
  // first header leaf reaches a focusable placed before the keyboard.
  testWidgets('Shift+Tab at the first header leaf exits backward', (
    tester,
  ) async {
    final controller = MathEditingController();
    final before = FocusNode(debugLabel: 'before-keyboard');
    addTearDown(before.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: <Widget>[
              Focus(
                focusNode: before,
                child: const SizedBox(height: 40, width: double.infinity),
              ),
              Expanded(child: MathKeyboard(controller: controller)),
            ],
          ),
        ),
      ),
    );
    await tester.pump();

    // Tab until the first header target holds focus (the before-box is
    // first in reading order, then the header targets).
    for (var i = 0; i < 4 && !_isHeaderFocused(); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    check(_isHeaderFocused()).isTrue;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    check(before.hasFocus).isTrue;
  });

  testWidgets('Enter and Space activate the focused key', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_keyboard(controller));
    await _switchToLetters(tester);

    await _focusKey(tester, 'a');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    check(controller.latex).equals('a');

    await _focusKey(tester, 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    check(controller.latex).equals('ab');
  });
}
