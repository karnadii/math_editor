/// Hardware Backspace/Delete, the pinned virtual Backspace
/// key and the platform/IME Backspace path all drive the same rules.
/// Every path runs on a real `MathField` and is compared to one shared
/// expected LaTeX + caret for a handful of documents.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, SlotSegment;

const Key _fieldKey = Key('surface-field');

/// The finder key sits on a `KeyedSubtree`; the label lives on the engine's
/// single semantics node beneath it.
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

/// Identity of the resulting caret, ignoring document-unique node ids.
String _caret(MathEditingController controller) =>
    '${controller.selection.isCollapsed}:'
    '${controller.selection.extent.slotPath.map((s) => s.slotIndex).join('.')}'
    '@${controller.selection.extent.offset}';

({String latex, String caret}) _result(MathEditingController controller) =>
    (latex: controller.latex, caret: _caret(controller));

typedef _Setup = void Function(MathEditingController controller);

class _Case {
  const _Case(
    this.label,
    this.latex,
    this.keys,
    this.expectedLatex,
    this.expectedCaret,
    this.setup,
  );

  final String label;
  final String latex;
  final List<String> keys;
  final String expectedLatex;
  final String expectedCaret;
  final _Setup setup;
}

void _caretAfterFraction(MathEditingController controller) {
  controller.selection = MathSelection.collapsed(MathPosition(offset: 1));
}

void _caretInDenominator(MathEditingController controller) {
  final fraction = controller.document.root.children.single as FractionNode;
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
      offset: 0,
    ),
  );
}

void _caretAtEndOfNumerator(MathEditingController controller) {
  final fraction = controller.document.root.children.single as FractionNode;
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
      offset: 1,
    ),
  );
}

void _caretBeforeFraction(MathEditingController controller) {
  controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
}

final List<_Case> _backspaceCases = <_Case>[
  const _Case(
    'x^2, two Backspaces',
    'x^2',
    ['Backspace', 'Backspace'],
    r'x^{}',
    'true:0@0',
    _noop,
  ),
  _Case(
    'after 1/2, two Backspaces',
    r'\frac{1}{2}',
    const ['Backspace', 'Backspace'],
    r'\frac{1}{}',
    'true:1@0',
    _caretAfterFraction,
  ),
  _Case(
    'start of a non-empty denominator',
    r'\frac{1}{2}',
    const ['Backspace'],
    r'\frac{1}{2}',
    'true:0@1',
    _caretInDenominator,
  ),
  _Case(
    'empty denominator of 1/',
    r'\frac{1}{}',
    const ['Backspace'],
    '1',
    'true:@1',
    _caretInDenominator,
  ),
];

final List<_Case> _deleteCases = <_Case>[
  _Case(
    'Delete before 1/2',
    r'\frac{1}{2}',
    const ['Delete'],
    r'\frac{1}{2}',
    'true:0@0',
    _caretBeforeFraction,
  ),
  _Case(
    'Delete at end of numerator',
    r'\frac{1}{2}',
    const ['Delete'],
    r'\frac{1}{2}',
    'true:1@0',
    _caretAtEndOfNumerator,
  ),
  _Case(
    'Delete in the empty last slot of 1/',
    r'\frac{1}{}',
    const ['Delete'],
    '1',
    'true:@1',
    _caretInDenominator,
  ),
];

void _noop(MathEditingController _) {}

/// Hardware keys, with the pinned virtual Backspace key as an alternative.
Future<({String latex, String caret})> _drive(
  WidgetTester tester,
  _Case testCase, {
  required bool virtual,
}) async {
  final controller = MathEditingController(initialLatex: testCase.latex);
  testCase.setup(controller);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: Column(
            children: <Widget>[
              MathField(
                key: _fieldKey,
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.custom,
              ),
            ],
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  // MathKeyboardViewInsets slides the keyboard in after focus.
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();

  for (final key in testCase.keys) {
    if (virtual) {
      await tester.tap(_key('Backspace'));
    } else {
      await tester.sendKeyEvent(
        key == 'Delete'
            ? LogicalKeyboardKey.delete
            : LogicalKeyboardKey.backspace,
      );
    }
    await tester.pump();
    await tester.pump();
  }
  return _result(controller);
}

/// Platform/IME deletion: report a shortened LaTeX mirror to the bridge.
Future<({String latex, String caret})> _ime(
  WidgetTester tester,
  _Case testCase,
) async {
  final controller = MathEditingController(initialLatex: testCase.latex);
  testCase.setup(controller);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          key: _fieldKey,
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();

  for (final _ in testCase.keys) {
    final mirror = tester.testTextInput.editingState!['text']! as String;
    final shortened = mirror.substring(0, mirror.length - 1);
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: shortened,
        selection: TextSelection.collapsed(offset: shortened.length),
      ),
    );
    await tester.pump();
  }
  return _result(controller);
}

void _checkResult(
  String path,
  _Case testCase,
  ({String latex, String caret}) r,
) {
  check(
    (r.latex, r.caret),
    because: '$path ${testCase.label}',
  ).equals((testCase.expectedLatex, testCase.expectedCaret));
}

void main() {
  for (final testCase in _backspaceCases) {
    testWidgets('${testCase.label}: hardware', (tester) async {
      _checkResult(
        'hardware',
        testCase,
        await _drive(tester, testCase, virtual: false),
      );
    });
    testWidgets('${testCase.label}: virtual key', (tester) async {
      _checkResult(
        'virtual',
        testCase,
        await _drive(tester, testCase, virtual: true),
      );
    });
    testWidgets('${testCase.label}: platform/IME', (tester) async {
      _checkResult('IME', testCase, await _ime(tester, testCase));
    });
  }

  for (final testCase in _deleteCases) {
    testWidgets('${testCase.label}: hardware Delete', (tester) async {
      _checkResult(
        'hardware',
        testCase,
        await _drive(tester, testCase, virtual: false),
      );
    });
  }
}
