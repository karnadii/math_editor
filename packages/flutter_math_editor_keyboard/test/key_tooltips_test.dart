/// Tests for Item 5: tooltips and semantic labels on cryptic keys.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Tooltip;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart'
    show buttonLabels, key, pumpRedesign, resetSurface;

void _switchTab(WidgetTester tester, String label) {
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(label);
}

void main() {
  group('Cryptic key tooltips and semantics', () {
    testWidgets('tooltips are present on all specified cryptic keys', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        size: const Size(800, 600),
        showDismissButton: true,
      );

      // 1. Dismiss button
      final dismissFinder = find.ancestor(
        of: find.byKey(const ValueKey<String>('math-keyboard-dismiss')),
        matching: find.byType(Tooltip),
      );
      expect(
        dismissFinder,
        findsOneWidget,
        reason: 'dismiss button has tooltip',
      );
      check(tester.widget<Tooltip>(dismissFinder).message)
          .equals('Dismiss keyboard');

      // 2. Tab key on the f(x) tab (Amendment 1 moved Tab off 123)
      _switchTab(tester, 'f(x)');
      await tester.pump();
      final tabFinder = find.descendant(
        of: key('fx.tab'),
        matching: find.byType(Tooltip),
      );
      expect(tabFinder, findsOneWidget, reason: 'fx.tab has tooltip');
      check(tester.widget<Tooltip>(tabFinder).message).equals('Tab');

      // 3. row-remove
      final rowRemoveFinder = find.descendant(
        of: key('fx.row-remove'),
        matching: find.byType(Tooltip),
      );
      expect(
        rowRemoveFinder,
        findsOneWidget,
        reason: 'fx.row-remove has tooltip',
      );
      check(tester.widget<Tooltip>(rowRemoveFinder).message)
          .equals('Remove row');

      // 4. col-remove
      final colRemoveFinder = find.descendant(
        of: key('fx.col-remove'),
        matching: find.byType(Tooltip),
      );
      expect(
        colRemoveFinder,
        findsOneWidget,
        reason: 'fx.col-remove has tooltip',
      );
      check(tester.widget<Tooltip>(colRemoveFinder).message)
          .equals('Remove column');

      // Switch to abc tab
      _switchTab(tester, 'abc');
      await tester.pump();

      // 5. text keyboard
      final textFinder = find.descendant(
        of: key('abc.text'),
        matching: find.byType(Tooltip),
      );
      expect(textFinder, findsOneWidget, reason: 'abc.text has tooltip');
      check(tester.widget<Tooltip>(textFinder).message).equals('Text keyboard');

      // 6. Shift
      final shiftFinder = find.descendant(
        of: key('abc.shift'),
        matching: find.byType(Tooltip),
      );
      expect(shiftFinder, findsOneWidget, reason: 'abc.shift has tooltip');
      check(tester.widget<Tooltip>(shiftFinder).message).equals('Shift');
    });

    testWidgets('cryptic keys retain their intended semantic labels', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester, showDismissButton: true);

      var labels = buttonLabels(tester);
      check(labels).contains('Dismiss keyboard');

      _switchTab(tester, 'f(x)');
      await tester.pump();
      labels = buttonLabels(tester);
      check(labels).contains('Tab, long-press for Previous cell, Next cell');
      check(labels).contains('Remove row');
      check(labels).contains('Remove column');

      _switchTab(tester, 'abc');
      await tester.pump();
      labels = buttonLabels(tester);
      check(labels).contains('Text keyboard');
      check(labels).contains('Shift');
    });

    testWidgets(
      'tapping ( inserts parenthesis and long-press opens alternates',
      (tester) async {
        resetSurface(tester);
        final controller = await pumpRedesign(tester);

        final lparen = key('123.lparen');
        expect(lparen, findsOneWidget);

        // Tap inserts '('
        await tester.tap(lparen);
        await tester.pump();
        check(controller.latex, because: 'latex contains paren').contains('(');

        // Long press opens alternate popup
        final gesture = await tester.startGesture(tester.getCenter(lparen));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump();

        expect(
          find.byKey(LayeredKeyboardWidgetKeys.alternatesPopup),
          findsOneWidget,
          reason: 'long press on ( opens alternate popup',
        );

        await gesture.up();
        await tester.pump();
      },
    );
  });
}
