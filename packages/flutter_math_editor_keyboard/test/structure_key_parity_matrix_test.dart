/// Parity matrix for the standard layout's structure keys.
///
/// Hardware is the reference: a virtual key must produce the same LaTeX and
/// the same caret as its hardware equivalent from every starting state. Keys
/// with no hardware single key (radical, templates, the absent nth-root key)
/// are checked against their documented empty-slot / first-slot behaviour
/// instead of being forced equal to an unrelated paste.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboardWidgetKeys;
import 'package:math_editor_core/math_editor_core.dart';
// ignore: implementation_imports
import 'package:math_editor_core/editor_internals.dart'
    show appendToCommand, startCommand;

import 'support/keyboard_pages.dart';

const Key _hardwareField = Key('matrix-parity-hardware');
const Key _virtualField = Key('matrix-parity-virtual');

enum _Start {
  empty,
  afterDigits,
  afterPower,
  afterDelimiter,
  afterRadical,
  insideNumerator,
  insideText,
  selection,
  commandBuffer,
}

/// `\text{}` is handled in its own test: the hosted keyboard stays on screen
/// in text mode, so character-like structure keys are
/// compared there too.
const List<_Start> _allStarts = <_Start>[
  _Start.empty,
  _Start.afterDigits,
  _Start.afterPower,
  _Start.afterDelimiter,
  _Start.afterRadical,
  _Start.insideNumerator,
  _Start.selection,
  _Start.commandBuffer,
];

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

void _setup(MathEditingController controller, _Start start) {
  switch (start) {
    case _Start.empty:
      return;
    case _Start.afterDigits:
      controller.latex = '12';
    case _Start.afterPower:
      controller.latex = 'x^2';
    case _Start.afterDelimiter:
      controller.latex = r'\left(a+b\right)';
    case _Start.afterRadical:
      controller.latex = r'\sqrt{x}';
    case _Start.insideNumerator:
      controller.latex = r'\frac{a}{b}';
      final fraction = controller.document.root.children.single as FractionNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
      );
    case _Start.insideText:
      controller.latex = r'\text{x}';
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 1,
        ),
      );
    case _Start.selection:
      controller.latex = 'a+b';
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 3),
      );
    case _Start.commandBuffer:
      var state = startCommand(controller.value, ids: controller.ids);
      for (final letter in 'alp'.split('')) {
        state = appendToCommand(state, letter);
      }
      controller.value = state;
  }
}

Widget _app({
  required MathEditingController hardware,
  required MathEditingController virtual,
  required FocusNode hardwareFocus,
  required FocusNode virtualFocus,
}) => MaterialApp(
  home: MathKeyboardViewInsets(
    // Math keys typing into a text body are part of what this file covers.
    allowTextKeyboard: false,
    child: Scaffold(
      body: Column(
        children: <Widget>[
          SizedBox(
            height: 80,
            child: MathField(
              key: _hardwareField,
              controller: hardware,
              focusNode: hardwareFocus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
          SizedBox(
            height: 80,
            child: MathField(
              key: _virtualField,
              controller: virtual,
              focusNode: virtualFocus,
              keyboardType: MathKeyboardType.custom,
            ),
          ),
        ],
      ),
    ),
  ),
);

/// Ids differ between fields; compare carets by slot index and offset.
String _caret(MathSelection selection) =>
    '${selection.isCollapsed}:'
    '${selection.base.slotPath.map((s) => s.slotIndex).join('.')}@${selection.base.offset}>'
    '${selection.extent.slotPath.map((s) => s.slotIndex).join('.')}@${selection.extent.offset}';

typedef _Pair = ({
  MathEditingController hardware,
  MathEditingController virtual,
  FocusNode hardwareFocus,
  FocusNode virtualFocus,
});

Future<_Pair> _pump(WidgetTester tester, _Start start) async {
  final hardware = MathEditingController();
  final virtual = MathEditingController();
  final hardwareFocus = FocusNode();
  final virtualFocus = FocusNode();
  addTearDown(hardwareFocus.dispose);
  addTearDown(virtualFocus.dispose);
  // A taller surface keeps the lower keyboard rows on screen for taps.
  await tester.binding.setSurfaceSize(const Size(1200, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    _app(
      hardware: hardware,
      virtual: virtual,
      hardwareFocus: hardwareFocus,
      virtualFocus: virtualFocus,
    ),
  );
  // Seed after the first frame: a non-collapsed selection or an open buffer
  // builds an overlay that needs a laid-out render box for its anchor.
  await tester.pump();
  _setup(hardware, start);
  _setup(virtual, start);
  hardwareFocus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
  return (
    hardware: hardware,
    virtual: virtual,
    hardwareFocus: hardwareFocus,
    virtualFocus: virtualFocus,
  );
}

Future<void> _focusVirtual(WidgetTester tester, _Pair pair) async {
  pair.virtualFocus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
}

Future<void> _hardwareChar(WidgetTester tester, String character) async {
  final key = switch (character) {
    '/' => LogicalKeyboardKey.slash,
    '^' => LogicalKeyboardKey.digit6,
    '_' => LogicalKeyboardKey.minus,
    _ => throw ArgumentError.value(character, 'character'),
  };
  await tester.sendKeyEvent(key, character: character);
  await tester.pump();
}

Future<void> _tapVirtual(
  WidgetTester tester,
  String label, {
  String? tab,
  String? alternateOf,
}) async {
  if (tab != null) {
    await showPage(tester, tab, settles: false);
    await tester.pump();
  }
  if (alternateOf case final id?) {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey<String>('math-key-$id'))),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveTo(
      tester.getCenter(find.byKey(LayeredKeyboardWidgetKeys.alternateCell(0))),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
    return;
  }
  await tester.tap(_vkey(label));
  await tester.pump();
}

void main() {
  group('virtual structure keys match their hardware equivalent', () {
    for (final (label, character, alternateOf) in <(String, String, String?)>[
      ('Fraction', '/', null),
      ('Power, long-press for Subscript', '^', null),
      // Subscript lives in the power key's popup on 123.
      ('Subscript', '_', '123.power'),
    ]) {
      for (final start in _allStarts) {
        testWidgets('$label from $start', (tester) async {
          final pair = await _pump(tester, start);

          pair.hardwareFocus.requestFocus();
          await tester.pump();
          await _hardwareChar(tester, character);
          final hardwareLatex = pair.hardware.latex;
          final hardwareCaret = _caret(pair.hardware.selection);

          await _focusVirtual(tester, pair);
          await _tapVirtual(tester, label, alternateOf: alternateOf);
          check(
            pair.virtual.latex,
            because: '$label from $start',
          ).equals(hardwareLatex);
          check(
            _caret(pair.virtual.selection),
            because: '$label caret from $start',
          ).equals(hardwareCaret);
        });
      }
    }
  });

  group('text mode keeps the custom keyboard', () {
    testWidgets('inside \\text{} the hardware slash and the virtual Fraction '
        'both type a literal slash', (tester) async {
      final pair = await _pump(tester, _Start.insideText);
      pair.hardwareFocus.requestFocus();
      await tester.pump();
      await _hardwareChar(tester, '/');
      check(pair.hardware.latex).equals(r'\text{x/}');

      await _focusVirtual(tester, pair);
      // The hosted keyboard stays visible in text mode, and
      // a character-like structure key stays literal instead of nesting.
      expect(_vkey('Fraction'), findsOneWidget);
      await _tapVirtual(tester, 'Fraction');
      check(pair.virtual.latex).equals(r'\text{x/}');
    });
  });

  group('structure keys without a hardware equivalent', () {
    for (final start in const <_Start>[
      _Start.empty,
      _Start.afterDigits,
      _Start.selection,
      _Start.commandBuffer,
    ]) {
      testWidgets('Square root from $start wraps but never deletes', (
        tester,
      ) async {
        final pair = await _pump(tester, start);
        await _focusVirtual(tester, pair);
        final virtual = pair.virtual;
        await _tapVirtual(tester, 'Square root, long-press for Nth root');
        if (start == _Start.selection) {
          check(virtual.latex).equals(r'\sqrt{a+b}');
          check(virtual.selection.extent.offset).equals(3);
        } else if (start == _Start.commandBuffer) {
          // Paste-style structural keys leave an open buffer untouched.
          check(virtual.latex, because: start.name).contains(r'\sqrt{}');
        } else {
          check(virtual.latex).contains(r'\sqrt{}');
        }
        check(
          virtual.selection.extent.slotPath,
          because: virtual.latex,
        ).isNotEmpty;
        check(virtual.selection.extent.offset == 0 || start == _Start.selection)
            .isTrue;
      });
    }

    test('the standard layout has no nth-root key', () {
      final labels = <String>[
        for (final tab in MathKeyboardLayout.standard.tabs)
          for (final row in tab.rows)
            for (final key in row) key.effectiveSemanticLabel,
      ];
      check(
        labels.where((label) => label.toLowerCase().contains('root')).toList(),
        because: 'radical keys in the standard layout',
      ).deepEquals(<String>['Square root']);
    });
  });

  group('template keys leave the caret in the first empty slot', () {
    for (final (label, expected) in <(String, String)>[
      ('Sum, long-press for Mean, Median, Standard deviation', r'\sum_{}^{}'),
      ('Integral, long-press for Derivative', r'\int_{}^{}'),
      (
        'Product, long-press for Combinations, Permutations, Factorial',
        r'\prod_{}^{}',
      ),
      ('Limit', r'\lim_{}'),
      ('Parenthesized matrix', r'\begin{pmatrix}&\\&\end{pmatrix}'),
      ('Bracketed matrix', r'\begin{bmatrix}&\\&\end{bmatrix}'),
      ('Cases, long-press for Aligned', r'\begin{cases}&\\&\end{cases}'),
      ('Floor', r'\operatorname{floor}\left(\right)'),
    ]) {
      testWidgets('$label inserts an empty template and enters slot 0', (
        tester,
      ) async {
        final pair = await _pump(tester, _Start.empty);
        await _focusVirtual(tester, pair);
        final virtual = pair.virtual;
        await _tapVirtual(tester, label, tab: 'fx');
        check(virtual.latex, because: label).equals(expected);
        check(
          virtual.selection.extent.slotPath,
          because: virtual.latex,
        ).isNotEmpty;
        check(virtual.selection.extent.slotPath.last.slotIndex).equals(0);
        check(virtual.selection.extent.offset).equals(0);
      });
    }

    testWidgets('Limit publishes no empty upper limit', (tester) async {
      final pair = await _pump(tester, _Start.empty);
      await _focusVirtual(tester, pair);
      final virtual = pair.virtual;
      await _tapVirtual(tester, 'Limit', tab: 'fx');
      check(virtual.latex).equals(r'\lim_{}');
      check(virtual.latex.contains('^{}')).isFalse;
      check(virtual.selection.extent.slotPath.single.slotIndex).equals(0);
      check(virtual.selection.extent.offset).equals(0);
    });
  });
}
