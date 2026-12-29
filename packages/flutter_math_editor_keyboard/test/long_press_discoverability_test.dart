/// Long-press alternates are discoverable visually and accessibly,
/// and the integral key's secondary action inserts a usable derivative.
///
/// Keys whose alternates have no corner badge (Σ/Π statistics and
/// combinatorics, the nth root under √, subscript under Power, aligned under
/// Cases, the derivative under the integral, and the Φ/φ and Υ alternates)
/// draw an in-label dots row under the glyph instead of a corner badge, and
/// their
/// spoken label names every alternate. Keys that already carry a badge
/// (π → ∞, ⌊ → ⌈, letters/digits) keep their plain label.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/export.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'redesign_support.dart' show key, keyBox, pumpRedesign, resetSurface;
import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart';

Future<void> _switch(WidgetTester tester, String label) async {
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(label);
  await tester.pump();
}

/// A structure goes back to the digits, so f(x) is opened for each one.
Future<void> _openFunctions(WidgetTester tester) async {
  await showPage(tester, 'fx', settles: false);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

/// Long-presses [keyId] and slides to alternate [alternateIndex], releasing
/// there (the same gesture the hosted calculator-key suite drives).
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

void _selectAll(MathEditingController controller) {
  controller.selection = MathSelection(
    base: MathPosition(offset: 0),
    extent: MathPosition(offset: controller.document.root.length),
  );
}

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('badgeless keys name their alternates and offer long-press', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    final handle = tester.ensureSemantics();
    try {
      // A digit has neither alternates nor a long-press action.
      final digit = tester.getSemantics(find.bySemanticsLabel('7').first);
      check(digit.getSemanticsData().hasAction(SemanticsAction.longPress))
          .isFalse;

      await _switch(tester, 'f(x)');
      for (final label in <String>[
        'Sum, long-press for Mean, Median, Standard deviation',
        'Product, long-press for Combinations, Permutations, Factorial',
        'Integral, long-press for Derivative',
        'Cases, long-press for Aligned',
        // Floor keeps its plain label: its ⌈ corner badge already
        // advertises the alternates visually.
        'Floor',
      ]) {
        final semantics = tester.getSemantics(
          find.bySemanticsLabel(label).first,
        );
        check(
          semantics.getSemanticsData().hasAction(SemanticsAction.longPress),
          because: label,
        ).isTrue;
      }

      await _switch(tester, '123');
      for (final label in <String>[
        'Square root, long-press for Nth root',
        'Power, long-press for Subscript',
      ]) {
        final semantics = tester.getSemantics(
          find.bySemanticsLabel(label).first,
        );
        check(
          semantics.getSemanticsData().hasAction(SemanticsAction.longPress),
          because: label,
        ).isTrue;
      }
    } finally {
      handle.dispose();
    }
  });

  for (final scale in <double>[1, 2]) {
    testWidgets('more-dots stay inside their keys at 360 dp ${scale}x', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester, textScale: scale);

      final expectations = <String, String>{
        '123.sqrt': '123',
        '123.power': '123',
        'fx.sum': 'f(x)',
        'fx.product': 'f(x)',
        'fx.cases': 'f(x)',
        'fx.integral': 'f(x)',
        'greek.phi': 'αβγ',
        'greek.upsilon': 'αβγ',
      };
      var currentLayer = '123';
      for (final entry in expectations.entries) {
        if (entry.value != currentLayer) {
          await _switch(tester, entry.value);
          currentLayer = entry.value;
        }
        final keyFinder = key(entry.key);
        // At 2x the 360 dp grid scrolls; bring the key into view first.
        await tester.ensureVisible(keyFinder.first);
        await tester.pump();
        final dotsFinder = find.descendant(
          of: keyFinder,
          matching: find.byKey(const ValueKey<String>('math-key-more-hint')),
        );
        check(
          dotsFinder.evaluate().length,
          because: '${entry.key} advertises its alternates with dots',
        ).equals(1);
        final keyRect = tester.getRect(keyBox(keyFinder).first);
        final dotsRect = tester.getRect(dotsFinder.first);
        check(
          dotsRect.left >= keyRect.left + 0.5 &&
              dotsRect.right <= keyRect.right - 0.5 &&
              dotsRect.top >= keyRect.top + 0.5 &&
              dotsRect.bottom <= keyRect.bottom - 0.5,
          because:
              '${entry.key} dots $dotsRect inside key $keyRect at ${scale}x',
        ).isTrue;
        check(
          dotsRect.top > keyRect.center.dy,
          because: '${entry.key} dots sit under the glyph at ${scale}x',
        ).isTrue;
        check(
          dotsRect.width,
          because: '${entry.key} dots are not degenerate at ${scale}x',
        ).isGreaterThan(4);
      }
    });
  }

  testWidgets('derivative alternate inserts into its body and exports', (
    tester,
  ) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);
    await _switch(tester, 'f(x)');

    await _chooseAlternate(tester, 'fx.integral', 0);
    check(controller.latex).equals(r'\frac{d}{dx}\left(\right)');

    // The caret starts in the empty body: typing fills it.
    controller.typeCharacter('x');
    await tester.pump();
    check(controller.latex).equals(r'\frac{d}{dx}\left(x\right)');

    final exported = MathExportConverter(
      options: const MathExportOptions(
        entryPoint: MathExportEntryPoint.expression,
      ),
    ).convertDocument(controller.document);
    check(exported.isSuccess).isTrue;
    final node = exported.node;
    check(node).isA<DerivativeExpression>();
    check((node! as DerivativeExpression).variable).equals('x');
  });

  testWidgets('derivative alternate wraps the selection in its body', (
    tester,
  ) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);
    await _switch(tester, 'f(x)');

    controller.latex = 'x+1';
    _selectAll(controller);
    await tester.pump();
    await _chooseAlternate(tester, 'fx.integral', 0);
    check(controller.latex).equals(r'\frac{d}{dx}\left(x+1\right)');

    // The caret lands after the wrapped content, still inside the body.
    controller.typeCharacter('2');
    await tester.pump();
    check(controller.latex).equals(r'\frac{d}{dx}\left(x+12\right)');
  });

  testWidgets('derivative insert and primary partial tap', (tester) async {
    resetSurface(tester);
    final controller = await pumpRedesign(tester);
    addTearDown(controller.dispose);
    await _switch(tester, 'f(x)');

    // The primary tap is unchanged.
    await tester.tap(find.byKey(const ValueKey<String>('math-key-fx.partial')));
    await tester.pump();
    check(controller.latex).equals(r'\partial');

    // The derivative insert is a single undo step.
    controller.latex = '';
    await tester.pump();
    await _chooseAlternate(tester, 'fx.integral', 0);
    check(controller.latex).equals(r'\frac{d}{dx}\left(\right)');
    controller.undo();
    await tester.pump();
    check(controller.latex).equals('');
  });

  testWidgets('hosted derivative alternate inserts into its body', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    await _pumpHostedField(tester, controller);

    await _chooseAlternate(tester, 'fx.integral', 0);
    check(controller.latex).equals(r'\frac{d}{dx}\left(\right)');
    controller.typeCharacter('y');
    await tester.pump();
    check(controller.latex).equals(r'\frac{d}{dx}\left(y\right)');
  });
}
