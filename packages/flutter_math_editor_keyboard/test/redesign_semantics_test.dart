/// Accessibility guards.
///
/// Exactly one button node per key and per tab, spoken labels from
/// `semanticLabel`, captions excluded, and a Material ancestor for the header
/// so no yellow debug underlines appear.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_config.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show ExcludeSemantics, Material, MaterialType;

import 'redesign_support.dart';
import 'support/keyboard_pages.dart' show layoutWithTabs, showPage;

void main() {
  for (final entry in redesignedStandardLayout.tabs.indexed) {
    final (tabIndex, tab) = entry;
    testWidgets('${tab.id} tab exposes exactly one node per control', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester);
      await _switchTo(tester, tab);

      final keys = tab.rows
          .expand((row) => row)
          .where((key) => key.behavior != MathKeyBehavior.gap)
          .toList();
      // The search, undo and redo are above them.
      final expected = keys.length + 3;
      check(
        buttonNodes(tester),
        because: 'button nodes on ${tab.id}',
      ).equals(expected);

      // Each key's KeyedSubtree hosts exactly one Semantics node.
      for (final key in keys) {
        final nodes = find.descendant(
          of: find.byKey(ValueKey<String>('math-key-${tab.id}.${key.id}')),
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.button == true,
          ),
        );
        check(
          nodes.evaluate().length,
          because: '${tab.id}.${key.id} semantics nodes',
        ).equals(1);
      }
    });

    testWidgets('${tab.id} tab speaks the declared labels only', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester);
      await _switchTo(tester, tab);
      // Keys without a corner badge announce their alternates
      // after the declared label ("…, long-press for …"); strip that
      // suffix so the comparison stays against the declared config labels.
      final labels = buttonLabels(tester).map((label) {
        final suffix = label.indexOf(', long-press for ');
        return suffix < 0 ? label : label.substring(0, suffix);
      }).toSet();
      final expected = <String>{
        for (final key in tab.rows.expand((row) => row))
          if (key.behavior != MathKeyBehavior.gap) key.effectiveSemanticLabel,
        'Search functions and symbols',
        'Undo',
        'Redo',
      };
      check(labels.difference(expected), because: 'unexpected labels').isEmpty;
      check(expected.difference(labels), because: 'missing labels').isEmpty;
    });
  }

  testWidgets('captions never become their own semantics node', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(1024, 768));
    await _switchTo(tester, redesignedStandardLayout.tabs.last);
    final labels = buttonLabels(tester);
    for (final caption in <String>['varepsilon', 'varphi']) {
      final text = find.text(caption);
      expect(text, findsOneWidget, reason: 'caption "$caption" is visible');
      expect(
        find.ancestor(
          of: text,
          matching: find.byWidgetPredicate(
            (widget) => widget is ExcludeSemantics && widget.excluding,
          ),
        ),
        findsOneWidget,
        reason: 'caption "$caption" is excluded from semantics',
      );
      check(
        labels.where((label) => label == caption).length,
        because: 'only the key node may speak "$caption"',
      ).equals(1);
    }
  });

  testWidgets('header has a transparent Material and an undecorated style', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);
    final label = find.descendant(
      of: tab('123'),
      matching: find.byWidgetPredicate((widget) => widget is Text),
    );
    final material = find.ancestor(
      of: label,
      matching: find.byWidgetPredicate((widget) => widget is Material),
    );
    expect(material, findsWidgets);
    check(
      tester.widget<Material>(material.first).type,
      because: 'header Material type',
    ).equals(MaterialType.transparency);
    final style = DefaultTextStyle.of(tester.element(label.first));
    check(style, because: 'DefaultTextStyle').isNotNull;
    check(
      style.style.decoration == null ||
          style.style.decoration == TextDecoration.none,
      because: 'no yellow debug underline',
    ).isTrue;
  });
}

Future<void> _switchTo(WidgetTester tester, MathKeyboardTab tab) async {
  await showPage(tester, tab.id!, settles: false);
  await tester.pump();
}
