/// The structure keys of the standard virtual keyboard must wrap
/// a selection instead of deleting it, must share the hardware `/` path for
/// fractions, and must leave templates empty with the caret in the first slot.
/// Ported from the investigation probe group K (`cursor_widget_probe_test.dart`).
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'support/keyboard_pages.dart';

Future<MathEditingController> _pumpField(
  WidgetTester tester, {
  String? latex,
}) async {
  final controller = MathEditingController(initialLatex: latex);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.custom,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  // Let the view-insets host slide the keyboard in.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return controller;
}

/// The finder key sits on a `KeyedSubtree`; the label lives on the engine's
/// single semantics node beneath it.
Finder _vkey(String label) => find.descendant(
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

Future<void> _openCalculusTab(WidgetTester tester) async {
  await showPage(tester, 'fx', settles: false);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

void main() {
  group('K. virtual keyboard structure keys', () {
    testWidgets('Fraction key after `12` grabs 12 like hardware `/`', (
      tester,
    ) async {
      final controller = await _pumpField(tester, latex: '12');
      await tester.tap(_vkey('Fraction'));
      await tester.pump();
      check(controller.latex).equals(r'\frac{12}{}');
      // A grabbed term leaves the caret in the empty denominator.
      check(controller.selection.extent.slotPath.single.slotIndex).equals(1);
    });

    testWidgets('Fraction key wraps a selection instead of deleting it', (
      tester,
    ) async {
      final controller = await _pumpField(tester, latex: 'a+b');
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 3),
      );
      await tester.pump();
      await tester.tap(_vkey('Fraction'));
      await tester.pump();
      check(controller.latex).equals(r'\frac{a+b}{}');
      check(controller.selection.extent.slotPath.single.slotIndex).equals(1);
    });

    testWidgets('Square root key wraps a selection instead of deleting '
        'it', (tester) async {
      final controller = await _pumpField(tester, latex: 'a+b');
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 3),
      );
      await tester.pump();
      await tester.tap(_vkey('Square root, long-press for Nth root'));
      await tester.pump();
      check(controller.latex).equals(r'\sqrt{a+b}');
      // Caret after the wrapped content, inside the radicand.
      check(controller.selection.extent.slotPath.single.slotIndex).equals(0);
      check(controller.selection.extent.offset).equals(3);
    });

    testWidgets('Matrix key leaves empty cells and puts the caret in the '
        'first cell', (tester) async {
      final controller = await _pumpField(tester);
      await _openCalculusTab(tester);
      await tester.tap(_vkey('Parenthesized matrix'));
      await tester.pump();
      check(controller.latex).equals(r'\begin{pmatrix}&\\&\end{pmatrix}');
      check(
        controller.selection.extent.slotPath,
        because: controller.latex,
      ).isNotEmpty;
      check(controller.selection.extent.slotPath.last.slotIndex).equals(0);
      check(controller.selection.extent.offset).equals(0);
    });

    testWidgets('Integral key uses empty bounds and puts the caret in '
        'the first limit', (tester) async {
      final controller = await _pumpField(tester);
      await _openCalculusTab(tester);
      await tester.tap(_vkey('Integral, long-press for Derivative'));
      await tester.pump();
      check(controller.latex).equals(r'\int_{}^{}');
      check(
        controller.selection.extent.slotPath,
        because: controller.latex,
      ).isNotEmpty;
      check(controller.selection.extent.slotPath.last.slotIndex).equals(0);
      check(controller.selection.extent.offset).equals(0);
    });
  });
}
