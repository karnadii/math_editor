/// Calculator function keys on the `f(x)` tab.
///
/// Fix four tabs and four rows, and the 360 dp grid has no
/// room for ten more visible keys. The calculator functions therefore live on
/// long-press alternates of semantically adjacent keys, each with a visible
/// corner hint.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart'
    show mathKeyMoreHint;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

MathKeyboardTab _tab(String id) =>
    redesignedStandardLayout.tabs.singleWhere((tab) => tab.id == id);

MathKeyConfig _key(String tabId, String keyId) =>
    _tab(tabId).rows.expand((row) => row).singleWhere((key) => key.id == keyId);

MathKeyConfig _anyKey(String keyId) {
  MathKeyConfig? found;
  void visit(MathKeyConfig key) {
    if (found != null) return;
    if (key.id == keyId) {
      found = key;
      return;
    }
    for (final alternate in key.alternates) {
      visit(alternate);
    }
  }

  for (final tab in redesignedStandardLayout.tabs) {
    for (final key in tab.rows.expand((row) => row)) {
      visit(key);
    }
  }
  final key = found;
  if (key == null) throw StateError('Missing key $keyId');
  return key;
}

List<String> _alternateIds(String tabId, String keyId) =>
    _key(tabId, keyId).alternates.map((key) => key.id!).toList();

Future<void> _pumpHostedField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: MathField(
            controller: controller,
            keyboardType: MathKeyboardType.custom,
            autofocus: true,
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  await showPage(tester, 'fx', settles: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

/// A function goes back to the digits, so f(x) is opened for each one.
Future<void> _openFunctions(WidgetTester tester) async {
  await showPage(tester, 'fx', settles: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _chooseAlternate(
  WidgetTester tester,
  String keyId,
  int alternateIndex,
) async {
  await _openFunctions(tester);
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(ValueKey<String>('math-key-$keyId'))),
  );
  await tester.pump(const Duration(milliseconds: 400));
  await gesture.moveTo(
    tester.getCenter(
      find.byKey(LayeredKeyboardWidgetKeys.alternateCell(alternateIndex)),
    ),
  );
  await tester.pump();
  await gesture.up();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  group('calculator keys on f(x)', () {
    test('rounding, modulo and factorial are reachable with visible hints', () {
      check(_alternateIds('fx', 'floor'))
          .deepEquals(<String>['ceil', 'round', 'mod']);
      check(_alternateIds('fx', 'product')).contains('factorial');
      check(_key('fx', 'floor').hint).equals('⌈');
      // Σ/Π leave their corners no room for a badge; the sentinel asks the
      // label for its in-label dots row instead.
      check(_key('fx', 'sum').hint).equals(mathKeyMoreHint);
      check(_key('fx', 'product').hint).equals(mathKeyMoreHint);
      check(
        _anyKey('aligned').id,
        because: 'aligned stays reachable through cases',
      ).equals('aligned');
      check(_key('fx', 'cases').alternates.map((key) => key.id).toList())
          .contains('aligned');
    });

    test('statistics and combinatorics stay with their families', () {
      check(_alternateIds('fx', 'sum'))
          .deepEquals(<String>['mean', 'median', 'stdev']);
      check(_alternateIds('fx', 'product'))
          .deepEquals(<String>['nCr', 'nPr', 'factorial']);
    });

    test('every calculator key has a stable id and semantic label', () {
      const ids = <String>[
        'floor',
        'ceil',
        'round',
        'mod',
        'factorial',
        'mean',
        'median',
        'stdev',
        'nCr',
        'nPr',
      ];
      for (final id in ids) {
        final key = _anyKey(id);
        check(key.id, because: id).equals(id);
        check((key.semanticLabel ?? '').isNotEmpty, because: id).isTrue;
        check(
          key.semanticLabel == id,
          because: '$id must not leak its id as the spoken label',
        ).isFalse;
      }
    });

    testWidgets(
      'hosted MathField taps and long-presses reach all 3 families and export',
      (tester) async {
        final controller = MathEditingController();
        await _pumpHostedField(tester, controller);

        // Primary tap on fx.floor enters its first argument.
        await _openFunctions(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('math-key-fx.floor')),
        );
        await tester.pump();
        check(controller.latex).equals(r'\operatorname{floor}\left(\right)');
        controller.typeCharacter('2');
        await tester.pump();
        check(controller.latex).equals(r'\operatorname{floor}\left(2\right)');
        final floorExport = MathExportConverter().convertDocument(
          controller.document,
        );
        check(floorExport.isSuccess).isTrue;

        // Long-press fx.floor for ceil, round, mod.
        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.floor', 0);
        check(controller.latex).equals(r'\operatorname{ceil}\left(\right)');

        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.floor', 1);
        check(controller.latex).equals(r'\operatorname{round}\left(\right)');
        controller.typeCharacter('1');
        controller.typeCharacter('.');
        controller.typeCharacter('5');
        await tester.pump();
        final roundExport = MathExportConverter().convertDocument(
          controller.document,
        );
        check(roundExport.isSuccess).isTrue;

        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.floor', 2);
        check(controller.latex).equals(r'\operatorname{mod}\left(,\right)');
        controller.typeCharacter('7');
        controller.moveCursor(TraversalDirection.right);
        controller.typeCharacter('3');
        await tester.pump();
        check(controller.latex).equals(r'\operatorname{mod}\left(7,3\right)');
        final modExport = MathExportConverter().convertDocument(
          controller.document,
        );
        check(modExport.isSuccess).isTrue;

        // Long-press fx.sum for mean, stdev.
        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.sum', 0);
        check(controller.latex).equals(r'\operatorname{mean}\left(\right)');

        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.sum', 2);
        check(controller.latex).equals(r'\operatorname{stdev}\left(\right)');

        // Long-press fx.product for nCr and postfix !.
        controller.latex = '';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.product', 0);
        check(controller.latex).equals(r'\operatorname{nCr}\left(,\right)');

        controller.latex = '5';
        await tester.pump();
        await _chooseAlternate(tester, 'fx.product', 2);
        check(controller.latex).equals('5!');
        final factExport = MathExportConverter().convertDocument(
          controller.document,
        );
        check(factExport.isSuccess).isTrue;
      },
    );

    testWidgets(
      'unary and binary calculator keys are 1-step Undo and wrap selection',
      (tester) async {
        final controller = MathEditingController();
        await _pumpHostedField(tester, controller);

        // 1-step Undo on unary floor.
        await _openFunctions(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('math-key-fx.floor')),
        );
        await tester.pump();
        check(controller.latex).equals(r'\operatorname{floor}\left(\right)');
        controller.undo();
        await tester.pump();
        check(controller.latex).equals('');

        // 1-step Undo on binary mod.
        await _chooseAlternate(tester, 'fx.floor', 2);
        check(controller.latex).equals(r'\operatorname{mod}\left(,\right)');
        controller.undo();
        await tester.pump();
        check(controller.latex).equals('');

        // Selection wrapping on unary floor.
        controller.latex = 'x+1';
        controller.selection = MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: controller.document.root.length),
        );
        await tester.pump();
        await _openFunctions(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('math-key-fx.floor')),
        );
        await tester.pump();
        check(controller.latex).equals(r'\operatorname{floor}\left(x+1\right)');

        // Selection wrapping on binary mod.
        controller.latex = '7';
        controller.selection = MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: controller.document.root.length),
        );
        await tester.pump();
        await _chooseAlternate(tester, 'fx.floor', 2);
        check(controller.latex).equals(r'\operatorname{mod}\left(7,\right)');
      },
    );
  });
}
