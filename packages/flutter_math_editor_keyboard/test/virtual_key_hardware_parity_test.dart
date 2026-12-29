/// Every key in the standard virtual layout must produce the
/// same LaTeX and caret as its hardware equivalent. Each case types the
/// hardware input into one `MathField` and taps the virtual key in another,
/// then compares.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        DelimiterNode,
        FractionNode,
        MathPosition,
        MathSelection,
        SlotSegment,
        mathDocumentFromLatex;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard, LayeredKeyboardWidgetKeys;

import 'support/keyboard_pages.dart';

const Key _hardwareKey = Key('parity-hardware');
const Key _virtualKey = Key('parity-virtual');

enum _Start {
  empty,
  afterAtom,
  delimiterEnd,
  selection,
  fraction,
  matrix,
  commandBuffer,
}

const List<_Start> _generalStates = <_Start>[
  _Start.empty,
  _Start.afterAtom,
  _Start.delimiterEnd,
  _Start.selection,
];

/// Enter/Backspace/Tab/Space and letters all have distinct behaviour while a
/// command buffer is open, so they are checked from that state too.
const List<_Start> _withCommandBuffer = <_Start>[
  ..._generalStates,
  _Start.commandBuffer,
];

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

LogicalKeyboardKey _logical(String character) {
  const map = <String, LogicalKeyboardKey>{
    '0': LogicalKeyboardKey.digit0,
    '1': LogicalKeyboardKey.digit1,
    '2': LogicalKeyboardKey.digit2,
    '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4,
    '5': LogicalKeyboardKey.digit5,
    '6': LogicalKeyboardKey.digit6,
    '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8,
    '9': LogicalKeyboardKey.digit9,
    'a': LogicalKeyboardKey.keyA,
    'b': LogicalKeyboardKey.keyB,
    'c': LogicalKeyboardKey.keyC,
    'd': LogicalKeyboardKey.keyD,
    'e': LogicalKeyboardKey.keyE,
    'f': LogicalKeyboardKey.keyF,
    'g': LogicalKeyboardKey.keyG,
    'h': LogicalKeyboardKey.keyH,
    'i': LogicalKeyboardKey.keyI,
    'j': LogicalKeyboardKey.keyJ,
    'k': LogicalKeyboardKey.keyK,
    'l': LogicalKeyboardKey.keyL,
    'm': LogicalKeyboardKey.keyM,
    'n': LogicalKeyboardKey.keyN,
    'o': LogicalKeyboardKey.keyO,
    'p': LogicalKeyboardKey.keyP,
    'q': LogicalKeyboardKey.keyQ,
    'r': LogicalKeyboardKey.keyR,
    's': LogicalKeyboardKey.keyS,
    't': LogicalKeyboardKey.keyT,
    'u': LogicalKeyboardKey.keyU,
    'v': LogicalKeyboardKey.keyV,
    'w': LogicalKeyboardKey.keyW,
    'x': LogicalKeyboardKey.keyX,
    'y': LogicalKeyboardKey.keyY,
    'z': LogicalKeyboardKey.keyZ,
    '\\': LogicalKeyboardKey.backslash,
    ' ': LogicalKeyboardKey.space,
    '/': LogicalKeyboardKey.slash,
    '-': LogicalKeyboardKey.minus,
    '=': LogicalKeyboardKey.equal,
    '.': LogicalKeyboardKey.period,
    '+': LogicalKeyboardKey.equal,
    '(': LogicalKeyboardKey.digit9,
    ')': LogicalKeyboardKey.digit0,
    '^': LogicalKeyboardKey.digit6,
    '_': LogicalKeyboardKey.minus,
  };
  return map[character] ?? LogicalKeyboardKey.keyA;
}

typedef _Driver = Future<void> Function(
  WidgetTester tester,
  MathEditingController controller,
);

_Driver _chars(String sequence) => (tester, controller) async {
  for (final character in sequence.split('')) {
    await tester.sendKeyEvent(_logical(character), character: character);
    await tester.pump();
  }
};

_Driver _control(
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
}) => (tester, controller) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(key);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
};

/// Templates and the square root have no single hardware key. Their reference
/// is the structural controller API the virtual key shares: pasting
/// a *prefilled* template is not equivalent because it leaves the caret after
/// the template and fills the slots the key must leave empty.
_Driver _insertTemplate(String latex) => (tester, controller) async {
  controller.insertStructure(
    mathDocumentFromLatex(latex, ids: controller.ids).root.children.single,
  );
  await tester.pump();
};

_Driver _insertMatrix(String environment) => (tester, controller) async {
  controller.insertMatrix(environment);
  await tester.pump();
};

_Driver _insertRadical = (tester, controller) async {
  controller.insertRadical();
  await tester.pump();
};

class _KeyCase {
  const _KeyCase(
    this.label,
    this.tab,
    this.driver, {
    this.states = _generalStates,
    this.shiftTabId,
    this.virtualKeyId,
    this.alternateOf,
    this.alternateIndex = 0,
  });

  final String label;
  final String? tab;
  final _Driver driver;
  final List<_Start> states;

  /// Stable finder id of the virtual key to tap when its spoken label changes
  /// with Shift (uppercase Greek is a `shifted` form).
  final String? virtualKeyId;

  /// Stable id of the key whose popup holds this key (a moved alternate).
  final String? alternateOf;

  /// The place of this key in that popup.
  final int alternateIndex;

  /// Tab id whose Shift key latches the modifier for [virtualKeyId].
  ///
  /// The engine controller survives the repeated `pumpWidget` calls inside one
  /// test, so Shift may already be latched from the previous start state; the
  /// driver taps it only when needed instead of toggling it off.
  final String? shiftTabId;
}

void _setup(MathEditingController controller, _Start start) {
  switch (start) {
    case _Start.empty:
      return;
    case _Start.afterAtom:
      controller.latex = 'a';
    case _Start.delimiterEnd:
      controller.latex = r'\left(a\right)';
      final delimiter =
          controller.document.root.children.single as DelimiterNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(delimiter.id, 0)],
          offset: 1,
        ),
      );
    case _Start.selection:
      controller.latex = 'ab';
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      );
    case _Start.fraction:
      controller.latex = r'\frac{a}{}';
      final fraction = controller.document.root.children.single as FractionNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
          offset: 1,
        ),
      );
    case _Start.matrix:
      controller.latex = r'\begin{pmatrix}a&b\\c&d\end{pmatrix}';
    case _Start.commandBuffer:
      var state = startCommand(controller.value);
      for (final letter in 'alpha'.split('')) {
        state = appendToCommand(state, letter);
      }
      controller.value = state;
  }
}

Widget _app({
  required MathEditingController hardware,
  required MathEditingController virtual,
  required MathClipboard hardwareClipboard,
  required FocusNode hardwareFocus,
  required FocusNode virtualFocus,
  required ValueChanged<String> onHardwareSubmitted,
  required ValueChanged<String> onVirtualSubmitted,
}) => MaterialApp(
  home: MathKeyboardViewInsets(
    child: Scaffold(
      body: Column(
        children: <Widget>[
          MathField(
            key: _hardwareKey,
            controller: hardware,
            clipboard: hardwareClipboard,
            focusNode: hardwareFocus,
            keyboardType: MathKeyboardType.custom,
            onSubmitted: onHardwareSubmitted,
          ),
          MathField(
            key: _virtualKey,
            controller: virtual,
            focusNode: virtualFocus,
            keyboardType: MathKeyboardType.custom,
            onSubmitted: onVirtualSubmitted,
          ),
        ],
      ),
    ),
  ),
);

/// Node ids differ between fields; compare carets by slot index and offset.
String _caret(MathSelection selection) =>
    '${selection.isCollapsed}:'
    '${selection.base.slotPath.map((s) => s.slotIndex).join('.')}@${selection.base.offset}>'
    '${selection.extent.slotPath.map((s) => s.slotIndex).join('.')}@${selection.extent.offset}';

Future<void> _checkCase(
  WidgetTester tester,
  _KeyCase keyCase,
  _Start start,
) async {
  final hardware = MathEditingController();
  final virtual = MathEditingController();
  final hardwareFocus = FocusNode();
  final virtualFocus = FocusNode();
  final hardwareSubmitted = <String>[];
  final virtualSubmitted = <String>[];
  final hardwareClipboard = InMemoryMathClipboard();
  _setup(hardware, start);
  _setup(virtual, start);
  addTearDown(() {
    hardwareFocus.dispose();
    virtualFocus.dispose();
  });

  await tester.pumpWidget(
    _app(
      hardware: hardware,
      virtual: virtual,
      hardwareClipboard: hardwareClipboard,
      hardwareFocus: hardwareFocus,
      virtualFocus: virtualFocus,
      onHardwareSubmitted: hardwareSubmitted.add,
      onVirtualSubmitted: virtualSubmitted.add,
    ),
  );

  hardwareFocus.requestFocus();
  await tester.pump();
  await keyCase.driver(tester, hardware);
  final hardwareLatex = hardware.latex;
  final hardwareCaret = _caret(hardware.selection);

  virtualFocus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump();
  if (keyCase.tab != null) {
    await showPage(tester, keyCase.tab!, settles: false);
    await tester.pump();
  }
  final alternateOf = keyCase.alternateOf;
  final keyId = keyCase.virtualKeyId;
  if (alternateOf != null) {
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(ValueKey<String>('math-key-$alternateOf'))),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await gesture.moveTo(
      tester.getCenter(
        find.byKey(
          LayeredKeyboardWidgetKeys.alternateCell(keyCase.alternateIndex),
        ),
      ),
    );
    await tester.pump();
    await gesture.up();
    await tester.pump();
  } else if (keyId == null) {
    await tester.tap(_key(keyCase.label));
    await tester.pump();
  } else {
    final engine = tester
        .widgetList<LayeredKeyboard>(find.byType(LayeredKeyboard))
        .single
        .controller;
    if (!engine.isShifted) {
      await tester.tap(
        find.byKey(ValueKey<String>('math-key-${keyCase.shiftTabId}.shift')),
      );
      await tester.pump();
    }
    await tester.tap(find.byKey(ValueKey<String>('math-key-$keyId')));
    await tester.pump();
  }

  check(
    virtual.latex,
    because: '${keyCase.label} from $start',
  ).equals(hardwareLatex);
  check(
    _caret(virtual.selection),
    because: '${keyCase.label} caret from $start',
  ).equals(hardwareCaret);
  // Submit callbacks are part of the hardware path too: an open buffer must
  // consume Enter, while a closed one submits the committed LaTeX.
  check(
    virtualSubmitted,
    because: '${keyCase.label} onSubmitted from $start',
  ).deepEquals(hardwareSubmitted);
}

List<_KeyCase> _basicCases() {
  final cases = <_KeyCase>[];
  for (final digit in <String>[
    '7',
    '8',
    '9',
    '4',
    '5',
    '6',
    '1',
    '2',
    '3',
    '0',
  ]) {
    cases.add(_KeyCase(digit, null, _chars(digit)));
  }
  cases.addAll(<_KeyCase>[
    _KeyCase('Decimal point', null, _chars('.')),
    _KeyCase('Divide', null, _chars(r'\div ')),
    _KeyCase('Multiply', null, _chars(r'\times ')),
    _KeyCase('Subtract', null, _chars('-')),
    _KeyCase('Add', null, _chars('+')),
    _KeyCase('Equals', null, _chars('=')),
    _KeyCase('Left parenthesis', null, _chars('(')),
    _KeyCase('Right parenthesis', null, _chars(')')),
    _KeyCase('Power, long-press for Subscript', null, _chars('^')),
    // Subscript lives in the power key's popup on 123.
    _KeyCase('Subscript', null, _chars('_'), alternateOf: '123.power'),
    // The Fraction key is the virtual `/` key, not `\frac ` command mode.
    _KeyCase('Fraction', null, _chars('/')),
    // No hardware key exists for a radical; compare against the shared
    // structural API (pasting `\sqrt ` cannot wrap a selection, D6b).
    _KeyCase('Square root, long-press for Nth root', null, _insertRadical),
    _KeyCase('Left arrow', null, _control(LogicalKeyboardKey.arrowLeft)),
    _KeyCase('Right arrow', null, _control(LogicalKeyboardKey.arrowRight)),
    _KeyCase('Up arrow', null, _control(LogicalKeyboardKey.arrowUp)),
    _KeyCase('Down arrow', null, _control(LogicalKeyboardKey.arrowDown)),
    _KeyCase(
      'Tab, long-press for Previous cell, Next cell',
      'fx',
      _control(LogicalKeyboardKey.tab),
      states: const <_Start>[_Start.fraction, _Start.commandBuffer],
    ),
    _KeyCase('Command', 'fx', _chars(r'\')),
  ]);
  return cases;
}

List<_KeyCase> _abcCases() {
  final cases = <_KeyCase>[];
  const letters = 'qwertyuiopasdfghjklzxcvbnm';
  for (final letter in letters.split('')) {
    cases.add(
      _KeyCase(
        letter,
        'abc',
        _chars(letter),
        states: letter == 'a' ? _withCommandBuffer : _generalStates,
      ),
    );
  }
  cases.addAll(<_KeyCase>[
    // Shift only toggles the keyboard's own case; the document is untouched.
    _KeyCase('Shift', 'abc', (tester, controller) async {}),
  ]);
  return cases;
}

List<_KeyCase> _commandCases(String tab, List<(String, String)> pairs) => [
  for (final (label, command) in pairs)
    _KeyCase(label, tab, _chars('\\$command ')),
];

/// Removed the dedicated uppercase-Greek keys: each capital is now the
/// `shifted` form of its lowercase key. The virtual side latches Shift by its
/// stable id, then taps the lowercase key by its stable id (the spoken label
/// changes while Shift is latched, so a label finder cannot be used).
List<_KeyCase> _uppercaseGreekCases() => [
  for (final capital in <String>[
    'Gamma',
    'Delta',
    'Theta',
    'Lambda',
    'Pi',
    'Sigma',
    'Phi',
    'Psi',
    'Omega',
    'Xi',
    'Upsilon',
  ])
    _KeyCase(
      capital,
      'greek',
      _chars('\\$capital '),
      shiftTabId: 'greek',
      virtualKeyId: 'greek.${capital.toLowerCase()}',
    ),
];

List<_KeyCase> _calculusCases() {
  final cases = <_KeyCase>[
    // Empty bounds and caret in the first slot, so the reference is the
    // structural insertion, not a paste of prefilled content.
    _KeyCase(
      'Sum, long-press for Mean, Median, Standard deviation',
      'fx',
      _insertTemplate(r'\sum_{}^{}'),
    ),
    _KeyCase(
      'Integral, long-press for Derivative',
      'fx',
      _insertTemplate(r'\int_{}^{}'),
    ),
    _KeyCase(
      'Product, long-press for Combinations, Permutations, Factorial',
      'fx',
      _insertTemplate(r'\prod_{}^{}'),
    ),
    _KeyCase('Limit', 'fx', _insertTemplate(r'\lim_{}')),
    _KeyCase('Rightwards arrow', 'fx', _chars(r'\to ')),
    _KeyCase('Parenthesized matrix', 'fx', _insertMatrix('pmatrix')),
    _KeyCase('Bracketed matrix', 'fx', _insertMatrix('bmatrix')),
    _KeyCase('Cases, long-press for Aligned', 'fx', _insertMatrix('cases')),
    // A calculator function key is a structural action, not a printable
    // sequence: with a selection it wraps that selection in the new call
    // (p24_calculator_keys_test). The reference therefore uses the same
    // controller action the key's preset delegates to, like the matrix and
    // template cases above.
    _KeyCase('Floor', 'fx', (tester, controller) async {
      controller.insertCalculatorFunction('floor');
      await tester.pump();
    }),
    _KeyCase('Ceiling', 'fx', (tester, controller) async {
      controller.insertCalculatorFunction('ceil');
      await tester.pump();
    }, alternateOf: 'fx.floor'),
    _KeyCase(
      'Previous cell',
      'fx',
      _control(
        LogicalKeyboardKey.arrowLeft,
        modifier: LogicalKeyboardKey.control,
      ),
      states: const <_Start>[_Start.matrix],
      alternateOf: 'fx.tab',
    ),
    _KeyCase(
      'Next cell',
      'fx',
      _control(
        LogicalKeyboardKey.arrowRight,
        modifier: LogicalKeyboardKey.control,
      ),
      states: const <_Start>[_Start.matrix],
      alternateOf: 'fx.tab',
      alternateIndex: 1,
    ),
    _KeyCase(
      'Remove row',
      'fx',
      _control(
        LogicalKeyboardKey.enter,
        modifier: LogicalKeyboardKey.control,
        shift: true,
      ),
      states: const <_Start>[_Start.matrix],
    ),
    _KeyCase(
      'Remove column',
      'fx',
      _control(LogicalKeyboardKey.period, modifier: LogicalKeyboardKey.control),
      states: const <_Start>[_Start.matrix],
    ),
  ];
  cases.addAll(
    _commandCases('fx', const <(String, String)>[
      ('Infinity', 'infty'),
      ('Partial derivative', 'partial'),
      ('Nabla', 'nabla'),
    ]),
  );
  return cases;
}

void main() {
  final cases = <_KeyCase>[
    ..._basicCases(),
    ..._abcCases(),
    ..._commandCases('fx', const <(String, String)>[
      ('Sine', 'sin'),
      ('Cosine', 'cos'),
      ('Tangent', 'tan'),
      ('Arcsine', 'arcsin'),
      ('Arccosine', 'arccos'),
      ('Arctangent', 'arctan'),
      ('Logarithm', 'log'),
      ('Natural logarithm', 'ln'),
      ('Exponential', 'exp'),
    ]),
    ..._commandCases('greek', const <(String, String)>[
      ('alpha', 'alpha'),
      ('beta', 'beta'),
      ('gamma', 'gamma'),
      ('delta', 'delta'),
      ('theta', 'theta'),
      ('lambda', 'lambda'),
      ('mu', 'mu'),
      ('pi', 'pi'),
      ('sigma', 'sigma'),
      ('phi, long-press for Phi, varphi', 'phi'),
      ('omega', 'omega'),
      ('epsilon', 'epsilon'),
      ('iota', 'iota'),
      ('kappa', 'kappa'),
      ('nu', 'nu'),
      ('zeta', 'zeta'),
      ('eta', 'eta'),
      ('xi', 'xi'),
      ('omicron', 'omicron'),
      ('rho', 'rho'),
      ('tau', 'tau'),
      ('upsilon, long-press for Upsilon', 'upsilon'),
      ('chi', 'chi'),
      ('psi', 'psi'),
      ('varepsilon', 'varepsilon'),
      ('varphi', 'varphi'),
    ]),
    ..._uppercaseGreekCases(),
    ..._calculusCases(),
    _KeyCase(
      'Backspace',
      null,
      _control(LogicalKeyboardKey.backspace),
      states: _withCommandBuffer,
    ),
    _KeyCase(
      'Enter',
      null,
      _control(LogicalKeyboardKey.enter),
      states: _withCommandBuffer,
    ),
  ];

  for (final keyCase in cases) {
    testWidgets('virtual "${keyCase.label}" matches its hardware key', (
      tester,
    ) async {
      for (final start in keyCase.states) {
        await _checkCase(tester, keyCase, start);
      }
    });
  }
}
