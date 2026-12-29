/// The keyboard presets.
///
/// These are the **default** presets:
/// [MathKeyboardLayout.standard] and [MathKeyboardLayout.basic] point at the
/// [redesignedStandardLayout] and [redesignedBasicLayout] objects defined
/// here. They stay in this library-internal file (not re-exported from the
/// package barrel) so the key tables remain reviewable on their own.
///
/// Every key reuses the shared preset helpers in `math_key_config.dart`, so a
/// tap runs exactly the same controller/sink operation as the old key with the
/// same semantic label. The visual fields (ids, label text, icons, captions,
/// roles, flex, shifted configs) are additive metadata; behaviors are declared
/// explicitly through [MathKeyBehavior].
library;

import 'package:flutter/widgets.dart' show IconData, TraversalDirection;
import 'package:material_ui/material_ui.dart' show Icons;

import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController, MathKeyboardInput;
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding;

import 'math_key_config.dart'
    show
        IconFace,
        LatexFace,
        MathKeyAction,
        MathKeyBehavior,
        MathKeyCharacterAction,
        MathKeyConfig,
        MathKeyFace,
        MathKeyFieldAction,
        MathKeyShowTabAction,
        MathKeyShowTextKeyboardAction,
        MathKeyboardLayout,
        MathKeyboardTab,
        TextFace,
        presetCalculatorFunction,
        presetInsert,
        presetKey,
        presetMatrix,
        presetTemplate;

import 'math_key_role_styles.dart' show MathKeyRole;
import 'math_keyboard_strings.dart' show MathKeyboardStrings;
import 'math_key_label.dart' show mathKeyMoreHint;
import 'math_keycap.dart'
    show mathKeycapCaretSlotColor, mathKeycapOtherSlotColor;

/// Filled, caret-target placeholder slot. `MathKeycap` replaces
/// this sentinel with the ambient `primary` before handing LaTeX to KaTeX.
const String _caretBox =
    '\\textcolor{$mathKeycapCaretSlotColor}{\\blacksquare}';

/// Outlined placeholder slot, drawn in `onSurfaceVariant`.
const String _otherBox = '\\textcolor{$mathKeycapOtherSlotColor}{\\square}';

/// Shipped user-facing strings; preset keys take their labels from here.
const MathKeyboardStrings _text = MathKeyboardStrings.standard;

/// A big operator with outlined upper and lower bounds.
String _boundedOperator(String command) =>
    '${command}_{$_otherBox}^{$_otherBox}';

/// The four redesigned tabs: `123`, `f(x)`, `abc` and `αβγ`.
///
/// Every tab has four rows; rows three and four are the pinned tail declared
/// with [MathKeyConfig.backspace] and [MathKeyConfig.enter] keys.
final MathKeyboardLayout redesignedStandardLayout = MathKeyboardLayout(
  List<MathKeyboardTab>.unmodifiable(<MathKeyboardTab>[
    _numbersTab(),
    _functionsTab(),
    _lettersTab(),
    _greekTab(),
  ]),
);

/// The `123` tab alone, as a calculator number pad.
///
/// It is the first tab of [redesignedStandardLayout], built from the same
/// keys. Only its three bottom-left keys differ: with no other tab to show, they
/// hold symbols that are long presses there.
final MathKeyboardLayout redesignedBasicLayout = MathKeyboardLayout(
  List<MathKeyboardTab>.unmodifiable(<MathKeyboardTab>[
    _numbersTab(corner: <MathKeyConfig>[_ltKey, _gtKey, _pmKey]),
  ]),
);

// --- Small construction helpers ---------------------------------------------

/// Builds a tab whose rows are unmodifiable.
///
/// [MathKeyboardTab]'s const constructor keeps the list it is given (and must
/// stay const for source compatibility), so the shipped presets go through
/// this helper: a host must not be able to mutate every keyboard in the
/// process by editing [MathKeyboardLayout.standard].
MathKeyboardTab _frozenTab({
  required String label,
  required List<List<MathKeyConfig>> rows,
  String? id,
  String? semanticLabel,
  bool? shiftable,
  bool returnsAfterInput = false,
}) => MathKeyboardTab(
  label: label,
  rows: List<List<MathKeyConfig>>.unmodifiable(
    rows.map(List<MathKeyConfig>.unmodifiable),
  ),
  id: id,
  semanticLabel: semanticLabel,
  shiftable: shiftable,
  returnsAfterInput: returnsAfterInput,
);

/// A single printable character that is inserted with `insertSymbol`.
MathKeyConfig _symbolKey(
  String symbol,
  String id, {
  String? semanticLabel,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  double flex = 1,
}) => presetKey(
  face: TextFace(symbol),
  action: MathKeyCharacterAction(symbol),
  semanticLabel: semanticLabel ?? symbol,
  id: id,
  alternates: alternates,
  flex: flex,
);

/// A key of the number pad, in its own shade so the pad stands out.
MathKeyConfig _digitKey(String digit) =>
    _symbolKey(digit, 'digit-$digit').copyWith(role: MathKeyRole.digit);

/// A single printable operator whose spoken label is a word, not its glyph.
MathKeyConfig _operatorKey(
  String symbol,
  String id,
  String semanticLabel, {
  String? face,
  double flex = 1,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) => presetKey(
  face: TextFace(face ?? symbol),
  action: MathKeyCharacterAction(symbol),
  semanticLabel: semanticLabel,
  id: id,
  flex: flex,
  alternates: alternates,
);

/// A command key such as `sin` or `\pi`: a text or KaTeX face, LaTeX insertion.
MathKeyConfig _commandKey(
  String latex,
  String id,
  String semanticLabel, {
  String? labelText,
  MathKeyFace? face,
  String? caption,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyConfig? shifted,
  String? hint,
  bool paste = false,
  double flex = 1,
}) => presetKey(
  face: face ?? (labelText == null ? LatexFace(latex) : TextFace(labelText)),
  action: presetInsert(latex, paste: paste),
  semanticLabel: semanticLabel,
  id: id,
  caption: caption,
  alternates: alternates,
  shifted: shifted,
  hint: hint,
  flex: flex,
);

/// A command whose FACE is a KaTeX keycap while its TAP inserts
/// [insertLatex]. Used for inverse trig functions, whose faces spell the
/// inserted name (`\arcsin`) rather than the ambiguous `\sin^{-1}` power
/// notation, which a host can also read as the reciprocal.
MathKeyConfig _commandKeycap(
  String displayLatex,
  String insertLatex,
  String id,
  String semanticLabel,
) => presetKey(
  face: LatexFace(displayLatex),
  action: presetInsert(insertLatex),
  semanticLabel: semanticLabel,
  id: id,
);

/// A structure key (fraction, radical, script, matrix, big operator).
///
/// Structure keys use a [LatexFace] so the translator renders their LaTeX with
/// placeholder boxes.
MathKeyConfig _structureKey(
  String latex,
  MathKeyAction action,
  String id,
  String semanticLabel, {
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  String? templateGroup,
  String? hint,
  double flex = 1,
}) => presetKey(
  face: LatexFace(latex),
  action: action,
  semanticLabel: semanticLabel,
  id: id,
  alternates: alternates,
  templateGroup: templateGroup,
  hint: hint,
  flex: flex,
);

/// A calculator function template key (`floor`, `mod`, `nCr`, ...).
///
/// The face is the plain function name (or [displayLatex]); the action inserts
/// an empty `\operatorname{name}\left(...\right)` call and leaves the caret in
/// its first argument. `\operatorname` is the spelling, so the node is a
/// `FunctionNode` and never a raw LaTeX fallback.
MathKeyConfig _calculatorFunctionKey(
  String name,
  String id,
  String semanticId, {
  bool binary = false,
  String? displayLatex,
  String? hint,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
}) {
  return presetKey(
    face: displayLatex == null ? TextFace(name) : LatexFace(displayLatex),
    action: presetCalculatorFunction(name, binary: binary),
    semanticLabel: _text.label(semanticId),
    id: id,
    hint: hint,
    alternates: alternates,
  );
}

/// A printable key routed through the smart character path.
///
/// This is the virtual key that shares the hardware path, including
/// the `<` and `>` keys and their parenthesised siblings.
MathKeyConfig _typedKey(
  String character,
  String id,
  String semanticLabel, {
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  bool isVariable = false,
}) => presetKey(
  face: TextFace(character, isItalic: isVariable),
  action: MathKeyCharacterAction(
    character,
    onController: (MathEditingController controller) =>
        controller.typeCharacter(character),
  ),
  semanticLabel: semanticLabel,
  id: id,
  alternates: alternates,
);

/// A caret-navigation key, from either the numbered or the letter tab.
MathKeyConfig _navigationKey(
  IconData icon,
  String id,
  String semanticLabel,
  TraversalDirection direction,
) => presetKey(
  face: IconFace(icon),
  action: null,
  semanticLabel: semanticLabel,
  id: id,
  role: MathKeyRole.function,
  behavior: switch (direction) {
    TraversalDirection.left => MathKeyBehavior.moveLeft,
    TraversalDirection.right => MathKeyBehavior.moveRight,
    TraversalDirection.up => MathKeyBehavior.moveUp,
    TraversalDirection.down => MathKeyBehavior.moveDown,
  },
);

/// A Greek glyph key.
///
/// [glyph] is the character KaTeX actually draws (`ϵ` for `\epsilon`, `ϕ` for
/// `\phi`); [name] is spoken and doubles as the default caption.
MathKeyConfig _greek(
  String latex,
  String glyph,
  String name,
  String id, {
  String? caption,
  List<MathKeyConfig> alternates = const <MathKeyConfig>[],
  MathKeyConfig? shifted,
  bool katexFace = false,
  String? hint,
}) => presetKey(
  face: katexFace ? LatexFace(latex) : TextFace(glyph),
  action: presetInsert(latex),
  semanticLabel: name,
  id: id,
  // The face is independent from the renderer: upright Greek uses themed Text;
  // commands whose required shape is missing from Roboto use an explicit KaTeX
  // face.
  caption: caption ?? name,
  hint: hint,
  alternates: alternates,
  shifted: shifted,
);

/// An uppercase Greek letter, used as a shifted config and as an alternate.
MathKeyConfig _capital(String latex, String glyph, String name) => presetKey(
  face: TextFace(glyph),
  action: presetInsert(latex),
  semanticLabel: name,
  caption: name,
);

/// The cluster separator used on the `123` and `f(x)` tabs.
MathKeyConfig _clusterGap() => MathKeyConfig.gap(flex: 0.3);

/// The `Command` key, shared by every tab.
MathKeyConfig _command() => presetKey(
  face: TextFace(r'\'),
  action: MathKeyCharacterAction(
    r'\',
    onController: (MathEditingController controller) =>
        controller.beginCommand(),
  ),
  semanticLabel: _text.label('key.command'),
  id: 'command',
  role: MathKeyRole.function,
);

/// The `Tab` key of the function tab: the next empty slot or matrix cell.
MathKeyConfig _tabKey() => presetKey(
  face: IconFace(Icons.keyboard_tab),
  action: MathKeyFieldAction(
    onController: (MathEditingController controller) => controller.smartTab(),
    onInput: (input) => input.tab(),
  ),
  semanticLabel: _text.label('key.tab'),
  tooltip: _text.label('key.tab'),
  id: 'tab',
  role: MathKeyRole.function,
  behavior: MathKeyBehavior.tab,
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_previousCellKey, _nextCellKey],
);

/// A left/right arrow pinned at the right of every tab.
MathKeyConfig _horizontalArrow({required bool left}) => _navigationKey(
  left ? Icons.arrow_back : Icons.arrow_forward,
  left ? 'left' : 'right',
  left ? _text.label('key.left') : _text.label('key.right'),
  left ? TraversalDirection.left : TraversalDirection.right,
);

/// The `Enter` key at the bottom-right of every tab.
final MathKeyConfig _enterKey = MathKeyConfig.enter(id: 'enter');

/// The `Backspace` key at the right edge of row three of every tab.
///
/// Two cached instances cover the narrow (`123`/`f(x)`) and wide (`abc`/
/// `αβγ`) variants, so every tab that uses the same width shares one config.
MathKeyConfig _backspace({double flex = 1.0}) =>
    flex == 1 ? _backspaceKey : _backspaceWideKey;

final MathKeyConfig _backspaceKey = MathKeyConfig.backspace(id: 'backspace');

final MathKeyConfig _backspaceWideKey = MathKeyConfig.backspace(
  id: 'backspace',
  flex: 1.5,
);

// --- Shared key catalogue ----------------------------------------------------
//
// One definition per shared key. Every tab composes these instances instead of
// rebuilding the same [MathKeyConfig] in place, so an id, flex, role or
// action can only change in one place. Variants that need different alternates
// or flex derive from the base instance with [MathKeyConfig.copyWith].

final MathKeyConfig _upKey = _navigationKey(
  Icons.arrow_upward,
  'up',
  _text.label('key.up'),
  TraversalDirection.up,
);

final MathKeyConfig _downKey = _navigationKey(
  Icons.arrow_downward,
  'down',
  _text.label('key.down'),
  TraversalDirection.down,
);

final MathKeyConfig _leftKey = _horizontalArrow(left: true);

final MathKeyConfig _rightKey = _horizontalArrow(left: false);

final MathKeyConfig _commandConfig = _command();

/// A key that shows the tab [tabId], as `ABC` and `?123` do on phones.
MathKeyConfig _pageKey(String label, String tabId, String semanticLabel) =>
    presetKey(
      face: TextFace(label),
      action: MathKeyShowTabAction(tabId),
      semanticLabel: semanticLabel,
      tooltip: semanticLabel,
      id: 'page-$tabId',
      role: MathKeyRole.function,
    );

/// Shows the letters. It stands in the place of the tab it is on.
final MathKeyConfig _lettersPageKey = _pageKey(
  'abc',
  'abc',
  _text.label('key.lettersPage'),
);

/// Goes home. The first key of every other tab.
final MathKeyConfig _numbersPageKey = _pageKey(
  '123',
  '123',
  _text.label('key.numbersPage'),
);

/// Shows the functions. The second key of every other tab.
final MathKeyConfig _functionsPageKey = _pageKey(
  'f(x)',
  'fx',
  _text.label('key.functionsPage'),
);

/// Shows the Greek letters from the Latin ones, which hold most of them.
final MathKeyConfig _greekPageKey = _pageKey(
  'αβγ',
  'greek',
  _text.label('key.greekPage'),
);

/// Switches to the regular keyboard. The third key of every tab.
final MathKeyConfig _textKeyboardKey = presetKey(
  face: const TextFace('Aa'),
  action: const MathKeyShowTextKeyboardAction(),
  semanticLabel: _text.label('key.textKeyboard'),
  tooltip: _text.label('key.textKeyboard'),
  id: 'text',
  role: MathKeyRole.function,
);

final MathKeyConfig _previousCellKey = presetKey(
  face: const IconFace(Icons.keyboard_double_arrow_left),
  action: MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.previousMatrixCell(),
    onInput: (input) => input.previousMatrixCell(),
  ),
  semanticLabel: _text.label('key.prevCell'),
  id: 'row-prev',
  role: MathKeyRole.function,
);

final MathKeyConfig _nextCellKey = presetKey(
  face: const IconFace(Icons.keyboard_double_arrow_right),
  action: MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.nextMatrixCell(),
    onInput: (input) => input.nextMatrixCell(),
  ),
  semanticLabel: _text.label('key.nextCell'),
  id: 'row-next',
  role: MathKeyRole.function,
);

final MathKeyConfig _tabConfig = _tabKey();

final MathKeyConfig _sumKey = _structureKey(
  _boundedOperator(r'\sum'),
  presetTemplate(r'\sum_{}^{}'),
  'sum',
  _text.label('key.sum'),
  templateGroup: 'Calculus',
);

final MathKeyConfig _integralKey = _structureKey(
  _boundedOperator(r'\int'),
  presetTemplate(r'\int_{}^{}'),
  'integral',
  _text.label('key.integral'),
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_derivativeKey],
  templateGroup: 'Calculus',
);

final MathKeyConfig _productKey = _structureKey(
  _boundedOperator(r'\prod'),
  presetTemplate(r'\prod_{}^{}'),
  'product',
  _text.label('key.product'),
  templateGroup: 'Calculus',
);

final MathKeyConfig _fractionKey = _structureKey(
  '\\frac{$_caretBox}{$_otherBox}',
  MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.typeCharacter('/'),
    onInput: (input) => input.insertFraction(),
  ),
  'fraction',
  _text.label('key.fraction'),
  templateGroup: 'Fractions',
);

final MathKeyConfig _powerKey = _structureKey(
  '$_caretBox^{$_otherBox}',
  MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.insertScript(superscript: true),
    onInput: (input) => input.insertScript(superscript: true),
  ),
  'power',
  _text.label('key.power'),
  templateGroup: 'Scripts',
);

final MathKeyConfig _subscriptKey = _structureKey(
  '${_caretBox}_{$_otherBox}',
  MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.insertScript(superscript: false),
    onInput: (input) => input.insertScript(superscript: false),
  ),
  'subscript',
  _text.label('key.subscript'),
);

final MathKeyConfig _powerWithSubscript = _powerKey.copyWith(
  // The subscript alternate has no text face to derive a corner badge
  // from, and the ■^□ glyph leaves the corner no room; the in-label dots
  // advertise it instead.
  hint: mathKeyMoreHint,
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[_subscriptKey]),
);

final MathKeyConfig _leftBracketKey = _typedKey(
  '[',
  'lbracket',
  _text.label('key.lbracket'),
);

final MathKeyConfig _rightBracketKey = _typedKey(
  ']',
  'rbracket',
  _text.label('key.rbracket'),
);

final MathKeyConfig _leftBraceKey = _typedKey(
  '{',
  'lbrace',
  _text.label('key.lbrace'),
);

final MathKeyConfig _rightBraceKey = _typedKey(
  '}',
  'rbrace',
  _text.label('key.rbrace'),
);

final MathKeyConfig _leftParenKey = _typedKey(
  '(',
  'lparen',
  _text.label('key.lparen'),
);

final MathKeyConfig _rightParenKey = _typedKey(
  ')',
  'rparen',
  _text.label('key.rparen'),
);

final MathKeyConfig _leftParenWithAlternates = _leftParenKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _leftBracketKey,
    _leftBraceKey,
  ]),
);

final MathKeyConfig _rightParenWithAlternates = _rightParenKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _rightBracketKey,
    _rightBraceKey,
  ]),
);

final MathKeyConfig _leKey = _commandKey(
  r'\le',
  'le-alt',
  _text.label('key.le'),
  labelText: '≤',
);

final MathKeyConfig _geKey = _commandKey(
  r'\ge',
  'ge-alt',
  _text.label('key.ge'),
  labelText: '≥',
);

final MathKeyConfig _neKey = _commandKey(
  r'\ne',
  'ne-alt',
  _text.label('key.ne'),
  labelText: '≠',
);

final MathKeyConfig _approxKey = _commandKey(
  r'\approx',
  'approx-alt',
  _text.label('key.approx'),
  labelText: '≈',
);

final MathKeyConfig _cdotKey = _commandKey(
  r'\cdot',
  'cdot-alt',
  _text.label('key.cdot'),
  labelText: '·',
);

final MathKeyConfig _plainLtKey = _typedKey('<', 'lt', _text.label('key.lt'));

final MathKeyConfig _ltKey = _plainLtKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[_leKey, _geKey]),
);

final MathKeyConfig _plainGtKey = _typedKey('>', 'gt', _text.label('key.gt'));

final MathKeyConfig _gtKey = _plainGtKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[_geKey, _leKey]),
);

final MathKeyConfig _minusKey = _operatorKey(
  '-',
  'minus',
  _text.label('key.minus'),
  face: '−',
);

final MathKeyConfig _plusKey = _operatorKey(
  '+',
  'plus',
  _text.label('key.plus'),
  alternates: <MathKeyConfig>[_pmKey],
);

/// The plus of the letter tabs, with the minus one short slide away.
final MathKeyConfig _plusWithMinus = _plusKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _minusKey,
    _pmKey,
  ]),
);

/// `=` holds the relations, with `<` one short slide away.
final MathKeyConfig _equalsKey = _operatorKey(
  '=',
  'equals',
  _text.label('key.equals'),
  alternates: <MathKeyConfig>[
    _plainLtKey,
    _plainGtKey,
    _leKey,
    _geKey,
    _neKey,
    _approxKey,
  ],
);

final MathKeyConfig _divideKey = _commandKey(
  r'\div',
  'divide',
  _text.label('key.divide'),
  labelText: '÷',
);

final MathKeyConfig _timesKey = _commandKey(
  r'\times',
  'times',
  _text.label('key.times'),
  labelText: '×',
  alternates: <MathKeyConfig>[_cdotKey],
);

final MathKeyConfig _infinityKey = _commandKey(
  r'\infty',
  'infinity',
  _text.label('key.infinity'),
  labelText: '∞',
);

final MathKeyConfig _degreeKey = presetKey(
  face: const TextFace('°'),
  // Match the decimal-to-radians conversion used by pasted degree symbols.
  action: presetInsert(r'\degree'),
  semanticLabel: _text.label('key.degree'),
  id: 'degree',
);

final MathKeyConfig _piKey = _commandKey(
  r'\pi',
  'pi',
  _text.label('key.pi'),
  labelText: 'π',
  alternates: <MathKeyConfig>[_infinityKey, _degreeKey],
);

final MathKeyConfig _nthRootKey = _structureKey(
  '\\sqrt[$_caretBox]{$_otherBox}',
  presetTemplate(r'\sqrt[]{ }'),
  'nth-root',
  _text.label('key.nthRoot'),
);

final MathKeyConfig _sqrtKey = _structureKey(
  '\\sqrt{$_caretBox}',
  MathKeyFieldAction(
    onController: (MathEditingController controller) =>
        controller.insertRadical(),
    onInput: (input) => input.insertRadical(),
  ),
  'sqrt',
  _text.label('key.sqrt'),
  // The nth-root alternate has no text face to derive a corner badge from,
  // and the √ glyph fills the keycap; the in-label dots advertise it instead.
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_nthRootKey],
  // No templateGroup: with alternates present, long-press opens the
  // alternates popup, so a group here would be dead configuration.
);

void _insertSquare(MathEditingController controller) =>
    controller.insertSquare();

void _insertSquareFromInput(MathKeyboardInput input) => input.insertSquare();

/// Inserts a first-order derivative `\frac{d}{dx}\left(…\right)` in ONE edit.
///
/// A non-collapsed selection becomes the body: its LaTeX is spliced into the
/// pasted string, so wrapping stays a single undoable paste instead of a
/// delete + insert + re-insert sequence. The caret lands in the body — right
/// after the wrapped content, or in the empty body — via one cursor move,
/// which is not an edit. A paste the construct policy rejects is a no-op and
/// leaves the caret (and selection) untouched.
void _insertDerivative(MathEditingController controller) {
  final selected = controller.selection.isCollapsed
      ? ''
      : controller.selectedLatex;
  final before = controller.latex;
  controller.insertLatex(
    r'\frac{d}{dx}\left('
    '$selected'
    r'\right)',
  );
  if (controller.latex != before) {
    controller.moveCursor(TraversalDirection.left);
  }
}

void _insertDerivativeFromInput(MathKeyboardInput input) {
  // No dedicated hosted operation exists for the derivative, so the hosted
  // path mirrors the template fallback: run on the controller unless a
  // raw-source transaction owns it (then the key is a no-op, as for template
  // and matrix keys on a sink without the structural operation).
  if (!ControllerHostBinding.of(input.controller).hasTransientEdit) {
    _insertDerivative(input.controller);
  }
}

/// The derivative alternate under the integral key: a secondary derivative
/// action outside the pinned rows, with an empty body slot for
/// the caret. Export reads the `\frac{d}{dx}` prefix plus body as a
/// first-order derivative.
final MathKeyConfig _derivativeKey = _structureKey(
  r'\frac{d}{dx}',
  MathKeyFieldAction(
    onController: _insertDerivative,
    onInput: _insertDerivativeFromInput,
  ),
  'd-dx',
  _text.label('key.derivative'),
);

final MathKeyConfig _partialKey = _commandKey(
  r'\partial',
  'partial',
  _text.label('key.partial'),
  labelText: '∂',
);

final MathKeyConfig _squareKey = _structureKey(
  '$_caretBox^2',
  MathKeyFieldAction(
    onController: _insertSquare,
    onInput: _insertSquareFromInput,
  ),
  'square',
  _text.label('key.square'),
  templateGroup: 'Scripts',
);

final MathKeyConfig _absKey = _structureKey(
  '\\left|$_caretBox\\right|',
  presetTemplate(r'\left|\right|'),
  'abs',
  _text.label('key.abs'),
  templateGroup: 'Delimiters',
);

final MathKeyConfig _pmKey = _symbolKey(
  '±',
  'pm',
  semanticLabel: _text.label('key.pm'),
);

final MathKeyConfig _commaKey = _symbolKey(
  ',',
  'comma',
  semanticLabel: _text.label('key.comma'),
  alternates: <MathKeyConfig>[
    _symbolKey(';', 'semicolon', semanticLabel: _text.label('key.semicolon')),
    _symbolKey(':', 'colon', semanticLabel: _text.label('key.colon')),
  ],
);

/// The decimal point holds the factorial, as calculators put them together.
final MathKeyConfig _dotKey = _operatorKey(
  '.',
  'dot',
  _text.label('key.dot'),
  alternates: <MathKeyConfig>[
    _factorialKey,
    _commandKey(r'\ldots', 'ldots', _text.label('key.ldots'), labelText: '…'),
  ],
);

final MathKeyConfig _xKey = _typedKey(
  'x',
  'x',
  _text.label('key.x'),
  isVariable: true,
  alternates: <MathKeyConfig>[
    for (final letter in const <String>['z', 't', 'n'])
      _typedKey(letter, letter, letter, isVariable: true),
  ],
);

final MathKeyConfig _yKey = _typedKey(
  'y',
  'y',
  _text.label('key.y'),
  isVariable: true,
  alternates: <MathKeyConfig>[
    for (final letter in const <String>['a', 'b', 'c'])
      _typedKey(letter, letter, letter, isVariable: true),
  ],
);

/// `(` alone holds every bracket, on tabs with no room for a pair.
final MathKeyConfig _bracketsKey = _leftParenKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _rightParenKey,
    _leftBracketKey,
    _leftBraceKey,
    _absKey,
  ]),
);

/// The power of the letter tabs, which have no key for a square.
final MathKeyConfig _powerWithSquare = _powerKey.copyWith(
  hint: '2',
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _squareKey,
    _subscriptKey,
  ]),
);

final MathKeyConfig _toKey = _commandKey(
  r'\to',
  'to',
  _text.label('key.to'),
  face: const LatexFace(r'\to'),
);

final MathKeyConfig _alignedKey = _structureKey(
  '\\begin{aligned}$_otherBox&=$_otherBox\\\\$_otherBox&=$_otherBox'
      '\\end{aligned}',
  presetMatrix('aligned'),
  'aligned',
  _text.label('key.aligned'),
);

final MathKeyConfig _casesKey = _structureKey(
  '\\begin{cases}$_otherBox&$_otherBox\\\\$_otherBox&$_otherBox'
      '\\end{cases}',
  presetMatrix('cases'),
  'cases',
  _text.label('key.cases'),
  // The aligned alternate has no text face for a corner badge, and the
  // matrix glyph leaves the corner no room; in-label dots advertise it
  // instead.
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_alignedKey],
  // No templateGroup: alternates win the long-press (see _sqrtKey).
);

// --- Calculator functions ----------------------------------------------------
//
// Four tabs and four rows are fixed, and the 360 dp grid
// cannot show ten more keys. Each family therefore lives on a long-press
// alternate of its semantic neighbour: rounding/modulo on the redundant
// visible `aligned` slot (`aligned` itself stays under `cases`), statistics on
// `sum`, and combinatorics plus factorial on `product`.

final MathKeyConfig _ceilKey = _calculatorFunctionKey(
  'ceil',
  'ceil',
  'key.ceil',
);

final MathKeyConfig _roundKey = _calculatorFunctionKey(
  'round',
  'round',
  'key.round',
);

final MathKeyConfig _modKey = _calculatorFunctionKey(
  'mod',
  'mod',
  'key.mod',
  binary: true,
);

final MathKeyConfig _floorKey = _calculatorFunctionKey(
  'floor',
  'floor',
  'key.floor',
  // The word does not fit a 30 dp key at the readable 0.75 floor; the
  // bracketed glyphs say "round down" and keep the keycap legible. The corner
  // hint advertises the `ceil` alternate (and the rest by long press).
  displayLatex: r'\lfloor x\rfloor',
  hint: '⌈',
  alternates: <MathKeyConfig>[_ceilKey, _roundKey, _modKey],
);

final MathKeyConfig _meanKey = _calculatorFunctionKey(
  'mean',
  'mean',
  'key.mean',
);

final MathKeyConfig _medianKey = _calculatorFunctionKey(
  'median',
  'median',
  'key.median',
);

final MathKeyConfig _stdevKey = _calculatorFunctionKey(
  'stdev',
  'stdev',
  'key.stdev',
);

// A corner badge would sit on the Σ ink at every key size, so the statistics
// alternates are advertised by the in-label dots row instead: the
// dots are a sibling under the glyph, clear of its ink at 360 dp and at 2x
// text scale by construction.
final MathKeyConfig _sumWithStatistics = _sumKey.copyWith(
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_meanKey, _medianKey, _stdevKey],
);

final MathKeyConfig _ncrKey = _calculatorFunctionKey(
  'nCr',
  'nCr',
  'key.ncr',
  binary: true,
);

final MathKeyConfig _nprKey = _calculatorFunctionKey(
  'nPr',
  'nPr',
  'key.npr',
  binary: true,
);

final MathKeyConfig _factorialKey = _symbolKey(
  '!',
  'factorial',
  semanticLabel: _text.label('key.factorial'),
);

final MathKeyConfig _productWithCombinatorics = _productKey.copyWith(
  // In-label dots instead of a corner badge, as on [_sumWithStatistics].
  hint: mathKeyMoreHint,
  alternates: <MathKeyConfig>[_ncrKey, _nprKey, _factorialKey],
);

/// The bottom row shared by every tab.
///
/// It starts with [corner], the three keys that show another tab or the regular
/// keyboard, and ends with the arrows and Enter, so the switches and the caret
/// keys never move under the thumb. `123` comes first and `f(x)` second on
/// every tab, and `abc` takes the place of the tab that is showing.
List<MathKeyConfig> _pinnedBottomRow({
  required List<MathKeyConfig> corner,
  required List<MathKeyConfig> middle,
}) => <MathKeyConfig>[...corner, ...middle, _leftKey, _rightKey, _enterKey];

/// The bottom row of both letter tabs: what stands between two letters.
///
/// `a^2+b^2=c^2` needs no other tab for its operators this way.
List<MathKeyConfig> _lettersBottomRow() => _pinnedBottomRow(
  corner: <MathKeyConfig>[_numbersPageKey, _functionsPageKey, _textKeyboardKey],
  middle: <MathKeyConfig>[
    _bracketsKey,
    _powerWithSquare,
    _plusWithMinus,
    _equalsKey,
  ],
);

// --- Pointing stick and radial menu ------------------------------------------

/// The choices of the radial menu on the letter tabs, from left to right.
///
/// Every one keeps its direction, and the scripts go where they stand in a
/// formula: a power up to the right, a subscript straight to the right.
final List<MathKeyConfig> radialMenuKeys = List<MathKeyConfig>.unmodifiable(
  <MathKeyConfig>[_sqrtKey, _fractionKey, _powerKey, _subscriptKey],
);

/// What the radial menu draws for [radialMenuKeys]: words, or an icon where
/// fonts often lack the glyphs.
const List<({String label, IconData? icon})> radialMenuFaces =
    <({String label, IconData? icon})>[
      (label: '√x', icon: null),
      (label: 'a/b', icon: null),
      (label: 'xⁿ', icon: Icons.superscript),
      (label: 'xₙ', icon: Icons.subscript),
    ];

/// `<` with the other comparisons, where it has a key of its own.
final MathKeyConfig _comparisonKey = _plainLtKey.copyWith(
  alternates: List<MathKeyConfig>.unmodifiable(<MathKeyConfig>[
    _plainGtKey,
    _leKey,
    _geKey,
  ]),
);

final MathKeyConfig _eKey = _typedKey(
  'e',
  'e',
  'e',
  isVariable: true,
  alternates: <MathKeyConfig>[_typedKey('i', 'i', 'i', isVariable: true)],
);

/// The key at the place of the arrow [key] while a pointing stick moves the
/// caret, or null for any other key.
///
/// These are the shipped tabs' next most useful keys: the comparisons,
/// factorial, the next empty box and e with the numbers, the derivative,
/// combinations, bars and a closing bracket with the functions, and what the
/// letters only have on a long press. A host's own arrow keys stay.
MathKeyConfig? arrowSubstitute(String? tabId, MathKeyConfig key) {
  final substitutes = switch (tabId) {
    '123' => <MathKeyConfig>[_comparisonKey, _factorialKey, _tabConfig, _eKey],
    'fx' => <MathKeyConfig>[_derivativeKey, _ncrKey, _absKey, _rightParenKey],
    'abc' ||
    'greek' => <MathKeyConfig>[_upKey, _downKey, _minusKey, _rightParenKey],
    _ => null,
  };
  if (substitutes == null) return null;
  final arrows = <MathKeyConfig>[_upKey, _downKey, _leftKey, _rightKey];
  final index = arrows.indexWhere((arrow) => identical(arrow, key));
  return index < 0 ? null : substitutes[index];
}

/// Whether [layout] has arrow keys that [arrowSubstitute] can replace.
bool hasArrowSubstitutes(MathKeyboardLayout layout) => layout.tabs.any(
  (tab) => tab.rows.any(
    (row) => row.any((key) => arrowSubstitute(tab.id, key) != null),
  ),
);

// --- Tab `123` ---------------------------------------------------------------

MathKeyboardTab _numbersTab({List<MathKeyConfig>? corner}) => _frozenTab(
  label: '123',
  id: '123',
  semanticLabel: _text.label('tab.123'),
  shiftable: false,
  rows: <List<MathKeyConfig>>[
    <MathKeyConfig>[
      _leftParenWithAlternates,
      _rightParenWithAlternates,
      _clusterGap(),
      _digitKey('7'),
      _digitKey('8'),
      _digitKey('9'),
      _divideKey,
      _clusterGap(),
      _fractionKey,
      _sqrtKey,
      _piKey,
    ],
    <MathKeyConfig>[
      _xKey,
      _yKey,
      _clusterGap(),
      _digitKey('4'),
      _digitKey('5'),
      _digitKey('6'),
      _timesKey,
      _clusterGap(),
      _squareKey,
      _powerWithSubscript,
      _absKey,
    ],
    <MathKeyConfig>[
      _commaKey,
      _equalsKey,
      _clusterGap(),
      _digitKey('1'),
      _digitKey('2'),
      _digitKey('3'),
      _minusKey,
      _clusterGap(),
      _upKey,
      _downKey,
      _backspace(),
    ],
    <MathKeyConfig>[
      for (final (index, key)
          in (corner ??
                  <MathKeyConfig>[
                    _lettersPageKey,
                    _functionsPageKey,
                    _textKeyboardKey,
                  ])
              .indexed) ...<MathKeyConfig>[
        // The third key stands in the first column of the number pad.
        if (index == 2) _clusterGap(),
        key,
      ],
      _digitKey('0'),
      _dotKey,
      _plusKey,
      _clusterGap(),
      _leftKey,
      _rightKey,
      _enterKey,
    ],
  ],
);

// --- Tab `f(x)` --------------------------------------------------------------

MathKeyboardTab _functionsTab() => _frozenTab(
  label: 'f(x)',
  id: 'fx',
  semanticLabel: _text.label('tab.fx'),
  shiftable: false,
  // People come here for one function or structure and type its argument on
  // the tab they came from.
  returnsAfterInput: true,
  rows: <List<MathKeyConfig>>[
    <MathKeyConfig>[
      // Wider faces keep the 17 sp function names above the readable 0.75
      // FittedBox floor on a 360 dp key.
      _commandKey(r'\sin', 'sin', _text.label('key.sine'), labelText: 'sin'),
      _commandKey(r'\cos', 'cos', _text.label('key.cosine'), labelText: 'cos'),
      _commandKey(r'\tan', 'tan', _text.label('key.tangent'), labelText: 'tan'),
      _clusterGap(),
      _sumWithStatistics,
      _integralKey,
      _productWithCombinatorics,
      _clusterGap(),
      _structureKey(
        '\\begin{pmatrix}$_otherBox&$_otherBox\\\\$_otherBox&$_otherBox'
            '\\end{pmatrix}',
        presetMatrix('pmatrix'),
        'pmatrix',
        _text.label('key.pmatrix'),
        templateGroup: 'Matrices',
      ),
      _structureKey(
        '\\begin{bmatrix}$_otherBox&$_otherBox\\\\$_otherBox&$_otherBox'
            '\\end{bmatrix}',
        presetMatrix('bmatrix'),
        'bmatrix',
        _text.label('key.bmatrix'),
        templateGroup: 'Matrices',
      ),
      _casesKey,
    ],
    <MathKeyConfig>[
      _commandKeycap(
        r'\arcsin',
        r'\arcsin',
        'arcsin',
        _text.label('key.arcsine'),
      ),
      _commandKeycap(
        r'\arccos',
        r'\arccos',
        'arccos',
        _text.label('key.arccosine'),
      ),
      _commandKeycap(
        r'\arctan',
        r'\arctan',
        'arctan',
        _text.label('key.arctangent'),
      ),
      _clusterGap(),
      _structureKey(
        '\\lim_{$_otherBox}',
        presetTemplate(r'\lim_{}'),
        'limit',
        _text.label('key.limit'),
        templateGroup: 'Calculus',
      ),
      _toKey,
      _infinityKey,
      _clusterGap(),
      _floorKey,
      presetKey(
        face: const TextFace('−row'),
        action: MathKeyFieldAction(
          onController: (MathEditingController controller) =>
              controller.removeMatrixRow(),
          onInput: (input) => input.removeMatrixRow(),
        ),
        semanticLabel: _text.label('key.removeRow'),
        tooltip: _text.label('key.removeRow'),
        id: 'row-remove',
        role: MathKeyRole.function,
      ),
      presetKey(
        face: const TextFace('−col'),
        action: MathKeyFieldAction(
          onController: (MathEditingController controller) =>
              controller.removeMatrixColumn(),
          onInput: (input) => input.removeMatrixColumn(),
        ),
        semanticLabel: _text.label('key.removeColumn'),
        tooltip: _text.label('key.removeColumn'),
        id: 'col-remove',
        role: MathKeyRole.function,
      ),
    ],
    <MathKeyConfig>[
      _commandKey(r'\log', 'log', _text.label('key.log'), labelText: 'log'),
      _commandKey(r'\ln', 'ln', _text.label('key.ln'), labelText: 'ln'),
      _commandKey(r'\exp', 'exp', _text.label('key.exp'), labelText: 'exp'),
      _clusterGap(),
      _partialKey,
      // Roboto has no ∇; the KaTeX face keeps the same insertion and semantics.
      _commandKey(
        r'\nabla',
        'nabla',
        _text.label('key.nabla'),
        face: const LatexFace(r'\nabla'),
      ),
      _commandConfig,
      _clusterGap(),
      _upKey,
      _downKey,
      _backspace(),
    ],
    _pinnedBottomRow(
      corner: <MathKeyConfig>[
        _numbersPageKey,
        _lettersPageKey,
        _textKeyboardKey,
      ],
      middle: <MathKeyConfig>[
        _clusterGap(),
        _bracketsKey,
        _powerWithSubscript,
        _tabConfig,
        _clusterGap(),
      ],
    ),
  ],
);

// --- Tab `abc` ---------------------------------------------------------------

/// An uppercase symbol used only as an alternate or a `shifted` config.
///
/// Finder ids belong to top-level keys, so alternates deliberately carry none.
MathKeyConfig _alternateSymbol(String symbol, {bool isVariable = false}) =>
    presetKey(
      face: TextFace(symbol, isItalic: isVariable),
      action: MathKeyCharacterAction(symbol),
      semanticLabel: symbol,
    );

/// A QWERTY letter key.
///
/// Its first alternate, which a short slide down types too, is [greek], the
/// letter at the same place of the `αβγ` tab, so most formulas need no trip
/// there. [digit] shares the physical key on a US layout. The uppercase letter
/// is an alternate and the explicit `shifted` config, so Shift never selects
/// another one.
MathKeyConfig _letter(String letter, {MathKeyConfig? greek, String? digit}) {
  final upper = _alternateSymbol(letter.toUpperCase(), isVariable: true);
  return presetKey(
    face: TextFace(letter, isItalic: true),
    action: MathKeyCharacterAction(letter),
    semanticLabel: letter,
    id: letter,
    hint: _greekHint(greek) ?? digit,
    alternates: <MathKeyConfig>[
      ?greek,
      if (digit != null) _alternateSymbol(digit),
      upper,
    ],
    shifted: upper,
  );
}

/// The corner glyph for a Greek alternate.
///
/// Letters KaTeX draws have no text face, so their caption names the glyph.
String? _greekHint(MathKeyConfig? greek) => switch (greek?.face) {
  null => null,
  TextFace(:final text) => text,
  _ => _greekGlyphs[greek!.semanticLabel],
};

MathKeyboardTab _lettersTab() => _frozenTab(
  label: 'abc',
  id: 'abc',
  semanticLabel: _text.label('tab.abc'),
  shiftable: true,
  rows: <List<MathKeyConfig>>[
    <MathKeyConfig>[
      _letter('q', greek: _theta, digit: '1'),
      _letter('w', greek: _omega, digit: '2'),
      _letter('e', greek: _epsilon, digit: '3'),
      _letter('r', greek: _rho, digit: '4'),
      _letter('t', greek: _tau, digit: '5'),
      _letter('y', greek: _psi, digit: '6'),
      _letter('u', greek: _upsilon, digit: '7'),
      _letter('i', greek: _iota, digit: '8'),
      // Omicron looks like the o itself.
      _letter('o', digit: '9'),
      _letter('p', greek: _pi, digit: '0'),
    ],
    <MathKeyConfig>[
      _letter('a', greek: _alpha),
      _letter('s', greek: _sigma),
      _letter('d', greek: _delta),
      _letter('f', greek: _phi),
      _letter('g', greek: _gamma),
      _letter('h', greek: _eta),
      _letter('j', greek: _xi),
      _letter('k', greek: _kappa),
      _letter('l', greek: _lambda),
      _greekPageKey,
    ],
    <MathKeyConfig>[
      MathKeyConfig.shift(id: 'shift', flex: 1.5),
      _letter('z', greek: _zeta),
      _letter('x', greek: _chi),
      _letter('c', greek: _varphi),
      _letter('v', greek: _varepsilon),
      _letter('b', greek: _beta),
      _letter('n', greek: _nu),
      _letter('m', greek: _mu),
      _backspace(flex: 1.5),
    ],
    _lettersBottomRow(),
  ],
);

// --- Tab `αβγ` ---------------------------------------------------------------

/// The glyphs of the letters KaTeX draws, for a corner hint in plain text.
const Map<String, String> _greekGlyphs = <String, String>{
  'epsilon': 'ε',
  'varepsilon': 'ε',
  'upsilon': 'υ',
  'phi': 'φ',
  'varphi': 'φ',
};

/// A Greek letter whose capital is its long press and its Shift.
MathKeyConfig _greekPair(
  String name,
  String glyph,
  String capitalName,
  String capitalGlyph, {
  bool katexFace = false,
  String? hint,
  List<MathKeyConfig> more = const <MathKeyConfig>[],
}) => _greek(
  '\\$name',
  glyph,
  name,
  name,
  katexFace: katexFace,
  hint: hint,
  alternates: <MathKeyConfig>[
    _capital('\\$capitalName', capitalGlyph, capitalName),
    ...more,
  ],
  shifted: _capital('\\$capitalName', capitalGlyph, capitalName),
);

final MathKeyConfig _theta = _greekPair('theta', 'θ', 'Theta', 'Θ');
final MathKeyConfig _omega = _greekPair('omega', 'ω', 'Omega', 'Ω');
final MathKeyConfig _epsilon = _greek(
  r'\epsilon',
  'ϵ',
  'epsilon',
  'epsilon',
  katexFace: true,
);
final MathKeyConfig _rho = _greek(r'\rho', 'ρ', 'rho', 'rho');
final MathKeyConfig _tau = _greek(r'\tau', 'τ', 'tau', 'tau');
final MathKeyConfig _psi = _greekPair('psi', 'ψ', 'Psi', 'Ψ');
final MathKeyConfig _upsilon = _greekPair(
  'upsilon',
  'υ',
  'Upsilon',
  'Υ',
  katexFace: true,
  // The KaTeX glyph nearly fills the key at 2x text scale, so a corner badge
  // would touch it; Υ stays reachable via Shift and long-press, and the
  // in-label dots advertise the long-press.
  hint: mathKeyMoreHint,
);
final MathKeyConfig _iota = _greek(r'\iota', 'ι', 'iota', 'iota');
final MathKeyConfig _omicron = _greek(r'\omicron', 'ο', 'omicron', 'omicron');
final MathKeyConfig _pi = _greekPair('pi', 'π', 'Pi', 'Π');
final MathKeyConfig _alpha = _greek(r'\alpha', 'α', 'alpha', 'alpha');
final MathKeyConfig _sigma = _greekPair('sigma', 'σ', 'Sigma', 'Σ');
final MathKeyConfig _delta = _greekPair('delta', 'δ', 'Delta', 'Δ');
final MathKeyConfig _varphiAlternate = _greek(
  r'\varphi',
  'φ',
  'varphi',
  'phi-variant',
  katexFace: true,
);
final MathKeyConfig _phi = _greekPair(
  'phi',
  'ϕ',
  'Phi',
  'Φ',
  katexFace: true,
  // In-label dots instead of a corner badge, as on upsilon: the KaTeX
  // φ glyph leaves the corner no room at 2x text scale.
  hint: mathKeyMoreHint,
  more: <MathKeyConfig>[_varphiAlternate],
);
final MathKeyConfig _gamma = _greekPair('gamma', 'γ', 'Gamma', 'Γ');
final MathKeyConfig _eta = _greek(r'\eta', 'η', 'eta', 'eta');
final MathKeyConfig _xi = _greekPair('xi', 'ξ', 'Xi', 'Ξ');
final MathKeyConfig _kappa = _greek(r'\kappa', 'κ', 'kappa', 'kappa');
final MathKeyConfig _lambda = _greekPair('lambda', 'λ', 'Lambda', 'Λ');
final MathKeyConfig _zeta = _greek(r'\zeta', 'ζ', 'zeta', 'zeta');
final MathKeyConfig _chi = _greek(r'\chi', 'χ', 'chi', 'chi');
final MathKeyConfig _varphi = _greek(
  r'\varphi',
  'φ',
  'varphi',
  'varphi',
  katexFace: true,
);
final MathKeyConfig _varepsilon = _greek(
  r'\varepsilon',
  'ε',
  'varepsilon',
  'varepsilon',
  katexFace: true,
);
final MathKeyConfig _beta = _greek(r'\beta', 'β', 'beta', 'beta');
final MathKeyConfig _nu = _greek(r'\nu', 'ν', 'nu', 'nu');
final MathKeyConfig _mu = _greek(r'\mu', 'μ', 'mu', 'mu');

/// Every letter sits where its Latin twin is on the `abc` tab, which offers it
/// as the first long press: hold `b` for β, or find β at the place of `b`.
MathKeyboardTab _greekTab() => _frozenTab(
  label: 'αβγ',
  id: 'greek',
  semanticLabel: _text.label('tab.greek'),
  shiftable: true,
  rows: <List<MathKeyConfig>>[
    <MathKeyConfig>[
      _theta,
      _omega,
      _epsilon,
      _rho,
      _tau,
      _psi,
      _upsilon,
      _iota,
      _omicron,
      _pi,
    ],
    <MathKeyConfig>[
      _alpha,
      _sigma,
      _delta,
      _phi,
      _gamma,
      _eta,
      _xi,
      _kappa,
      _lambda,
      _lettersPageKey,
    ],
    <MathKeyConfig>[
      MathKeyConfig.shift(id: 'shift', flex: 1.5),
      _zeta,
      _chi,
      _varphi,
      _varepsilon,
      _beta,
      _nu,
      _mu,
      _backspace(flex: 1.5),
    ],
    _lettersBottomRow(),
  ],
);
