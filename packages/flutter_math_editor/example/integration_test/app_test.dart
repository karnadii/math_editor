// ignore_for_file: avoid_dynamic_calls
import 'dart:convert' show jsonEncode;
import 'dart:ui' show FrameTiming;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, PhysicalKeyboardKey, SystemChannels;
import 'package:flutter/widgets.dart'
    show
        Axis,
        FocusManager,
        Key,
        Offset,
        Rect,
        Scrollable,
        ScrollableState,
        Semantics,
        Size,
        Text;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart' show MathField;
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart'
    show MathKeyboard;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        ChemistryNode,
        MathPosition,
        MathSelection,
        RawLatexNode,
        SymbolKind,
        SymbolNode;
import 'package:math_editor_example/main.dart' as app;
import 'package:math_editor_example/many_fields.dart'
    show ManyFieldsApp, manyFieldsCount;

import 'memory_native.dart'
    if (dart.library.js_interop) 'memory_web.dart'
    as memory;

const Key latexKey = Key('latex-readout');
const Key caretKey = Key('caret-readout');
const Key selectionKey = Key('selection-readout');
const Key readOnlyKey = Key('readonly-readout');
const Key readOnlyToggleKey = Key('read-only-toggle');
const Key softWrapToggleKey = Key('soft-wrap-toggle');
const Key debugToggleKey = Key('debug-toggle');
const Key evaluateKey = Key('evaluate-button');
const Key evaluationKey = Key('evaluation-readout');
const Key mathFieldKey = Key('math-field');
const Key loadChemistryKey = Key('load-chemistry-button');
const String _chemistryReaction = r'\ce{2H2 + O2 -> 2H2O}';
const String _editedChemistryReaction = r'\ce{3H2 + O2 -> 2H2O}';

/// The playground field's math render box, found through the widget tree.
///
/// The concrete box type lives in the package's `src/`, which the example is
/// not allowed to import (architecture guard), so the widget is located by its
/// runtime type and wrapped in the small typed view below. The file-level
/// `avoid_dynamic_calls` ignore covers exactly that untyped access.
_MathBox _mathBox(WidgetTester tester) {
  // The playground mounts several fields (the main one, three expression
  // rows and the number field). Anchor on the keyed main field so the finder
  // stays unambiguous; matching every MathField would throw "Too many
  // elements" from tester.renderObject.
  final finder = find.descendant(
    of: find.byKey(mathFieldKey),
    matching: find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == 'RenderMathEditable',
    ),
  );
  return _MathBox(tester.renderObject(finder));
}

/// Typed view over the members these host diagnostics read.
class _MathBox {
  _MathBox(this._box);

  final dynamic _box;

  _HitMap get hitMap => _HitMap(_box.hitMap);
  bool get softWrap => _box.softWrap as bool;
  Size get size => _box.size as Size;
  List<Rect> get debugErrorRects =>
      (_box.debugErrorRects as List<Object?>).cast<Rect>();
  Offset localToGlobal(Offset offset) => _box.localToGlobal(offset) as Offset;
}

/// Typed view over the render box's hit map.
class _HitMap {
  _HitMap(this._map);

  final dynamic _map;

  Rect get rootCaretRect => _map.rootCaretRect as Rect;
  List<_Hit> get hitBoxes => <_Hit>[
    for (final hit in _map.hitBoxes as List<Object?>) _Hit(hit),
  ];
  List<_Line> get lines => <_Line>[
    for (final line in _map.lines as List<Object?>) _Line(line),
  ];
  Rect caretRect(MathPosition position) => _map.caretRect(position) as Rect;
  int lineForCaret(MathPosition position) => _map.lineForCaret(position) as int;
}

/// Typed view over one hit box.
class _Hit {
  _Hit(this._hit);

  final dynamic _hit;

  _HitRef get ref => _HitRef(_hit.ref);
  MathPosition get position => _hit.position as MathPosition;
  Rect get rect => _hit.rect as Rect;
}

/// Typed view over a hit box's source reference.
class _HitRef {
  _HitRef(this._ref);

  final dynamic _ref;

  String get nodeId => _ref.nodeId as String;
  bool get isRoot => _ref.isRoot as bool;
  int? get slotIndex => _ref.slotIndex as int?;
}

/// Typed view over one visual line.
class _Line {
  _Line(this._line);

  final dynamic _line;

  Rect get rect => _line.rect as Rect;
}

/// Per-flow outcomes, exported to the driver through `reportData['flows']`.
/// `flutter drive` prints them as `FLOW <entry>` so every target records which
/// flows actually ran, not just an aggregate "All tests passed."
final List<String> _flowResults = <String>[];

final Map<String, LogicalKeyboardKey> _letters = <String, LogicalKeyboardKey>{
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
};

/// Printable characters for every key the flows press. The app routes all
/// printable input through `KeyEvent.character`, and Flutter's test key
/// simulator does not derive shifted characters, so each event must carry the
/// character a real OS layout would produce.
final Map<LogicalKeyboardKey, String> _keyCharacters =
    <LogicalKeyboardKey, String>{
      for (final entry in _letters.entries) entry.value: entry.key,
      LogicalKeyboardKey.digit0: '0',
      LogicalKeyboardKey.digit1: '1',
      LogicalKeyboardKey.digit2: '2',
      LogicalKeyboardKey.digit3: '3',
      LogicalKeyboardKey.digit4: '4',
      LogicalKeyboardKey.digit5: '5',
      LogicalKeyboardKey.digit6: '6',
      LogicalKeyboardKey.digit7: '7',
      LogicalKeyboardKey.digit8: '8',
      LogicalKeyboardKey.digit9: '9',
      LogicalKeyboardKey.backslash: r'\',
      LogicalKeyboardKey.slash: '/',
      LogicalKeyboardKey.bracketLeft: '[',
      LogicalKeyboardKey.bracketRight: ']',
      LogicalKeyboardKey.minus: '-',
      LogicalKeyboardKey.equal: '=',
      LogicalKeyboardKey.period: '.',
      LogicalKeyboardKey.space: ' ',
    };

/// Physical keys for every logical key the flows press.
///
/// Web release builds strip [PhysicalKeyboardKey.debugName] (it is assert-only),
/// so Flutter's key simulator cannot infer the physical key and throws a null
/// check. Supplying the physical key explicitly keeps the release integration
/// target runnable.
PhysicalKeyboardKey _physicalKeyFor(LogicalKeyboardKey key) {
  if (key == LogicalKeyboardKey.shift) return PhysicalKeyboardKey.shiftLeft;
  if (key == LogicalKeyboardKey.control) return PhysicalKeyboardKey.controlLeft;
  final id = key.keyId;
  if (id >= LogicalKeyboardKey.keyA.keyId &&
      id <= LogicalKeyboardKey.keyZ.keyId) {
    return PhysicalKeyboardKey(0x00070004 + id - LogicalKeyboardKey.keyA.keyId);
  }
  if (id >= LogicalKeyboardKey.digit1.keyId &&
      id <= LogicalKeyboardKey.digit9.keyId) {
    return PhysicalKeyboardKey(
      0x0007001e + id - LogicalKeyboardKey.digit1.keyId,
    );
  }
  return _specialPhysicalKeys[key]!;
}

final Map<LogicalKeyboardKey, PhysicalKeyboardKey> _specialPhysicalKeys =
    <LogicalKeyboardKey, PhysicalKeyboardKey>{
      LogicalKeyboardKey.digit0: PhysicalKeyboardKey.digit0,
      LogicalKeyboardKey.arrowDown: PhysicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft: PhysicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight: PhysicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp: PhysicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.backslash: PhysicalKeyboardKey.backslash,
      LogicalKeyboardKey.backspace: PhysicalKeyboardKey.backspace,
      LogicalKeyboardKey.bracketLeft: PhysicalKeyboardKey.bracketLeft,
      LogicalKeyboardKey.bracketRight: PhysicalKeyboardKey.bracketRight,
      LogicalKeyboardKey.delete: PhysicalKeyboardKey.delete,
      LogicalKeyboardKey.end: PhysicalKeyboardKey.end,
      LogicalKeyboardKey.enter: PhysicalKeyboardKey.enter,
      LogicalKeyboardKey.equal: PhysicalKeyboardKey.equal,
      LogicalKeyboardKey.escape: PhysicalKeyboardKey.escape,
      LogicalKeyboardKey.home: PhysicalKeyboardKey.home,
      LogicalKeyboardKey.minus: PhysicalKeyboardKey.minus,
      LogicalKeyboardKey.period: PhysicalKeyboardKey.period,
      LogicalKeyboardKey.slash: PhysicalKeyboardKey.slash,
      LogicalKeyboardKey.space: PhysicalKeyboardKey.space,
      LogicalKeyboardKey.tab: PhysicalKeyboardKey.tab,
    };

/// The character a printable [key] produces, honouring shifted punctuation
/// that the OS layout derives (Shift+6 = `^`, Shift+9 = `(`, and so on).
String? _characterFor(LogicalKeyboardKey key, bool shift) {
  if (shift) {
    if (key == LogicalKeyboardKey.digit6) return '^';
    if (key == LogicalKeyboardKey.digit9) return '(';
    if (key == LogicalKeyboardKey.digit0) return ')';
    if (key == LogicalKeyboardKey.equal) return '+';
    if (key == LogicalKeyboardKey.minus) return '_';
    if (key == LogicalKeyboardKey.bracketLeft) return '{';
    if (key == LogicalKeyboardKey.bracketRight) return '}';
  }
  return _keyCharacters[key];
}

String _readout(WidgetTester tester, Key key) =>
    tester.widget<Text>(find.byKey(key)).data ?? '';

void _expectLatex(WidgetTester tester, String expected) {
  check(_readout(tester, latexKey)).equals(expected);
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
  String? character,
}) async {
  if (modifier != null) {
    await tester.sendKeyDownEvent(
      modifier,
      physicalKey: _physicalKeyFor(modifier),
    );
  }
  if (shift) {
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.shift,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
  }
  // Control keys (arrows, Tab, Backspace, Escape, Home/End, modifiers) have no
  // printable character and are left to the Shortcuts/Actions pipeline.
  final effective = modifier == null
      ? (character ?? _characterFor(key, shift))
      : null;
  await tester.sendKeyEvent(
    key,
    character: effective,
    physicalKey: _physicalKeyFor(key),
  );
  if (shift) {
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.shift,
      physicalKey: PhysicalKeyboardKey.shiftLeft,
    );
  }
  if (modifier != null) {
    await tester.sendKeyUpEvent(
      modifier,
      physicalKey: _physicalKeyFor(modifier),
    );
  }
  await tester.pump();
  await tester.pump();
}

Future<void> _typeCommand(WidgetTester tester, String name) async {
  await _press(tester, LogicalKeyboardKey.backslash);
  for (final letter in name.split('')) {
    await _press(tester, _letters[letter]!);
  }
  await _press(tester, LogicalKeyboardKey.space);
}

Future<void> _launchApp(WidgetTester tester) async {
  app.main();
  await tester.pump();
  // The caret blinks forever, so pumpAndSettle would time out. Advance the
  // keyboard's 180 ms slide animation with a bounded pump instead.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  // Diagnostics are opt-in in the product-facing playground. Integration
  // flows enable them so their authoritative readouts remain available.
  await tester.tap(find.byKey(debugToggleKey));
  await tester.pump();
  // Web release builds can take longer than the animation pump to attach the
  // render box. Wait for it instead of racing the first layout: the focus tap
  // below needs the root caret rect, which only exists after attachment.
  await _waitForAttachedRenderBox(tester);
  // Guarantee the field owns primary focus even on a cold first launch. The
  // field's hit target hugs its formula, so tap its root caret rather than the
  // center of its row-spanning surrogate render box.
  final box = _mathBox(tester);
  final root = box.hitMap.rootCaretRect;
  await tester.tapAt(box.localToGlobal(Offset(root.left + 2, root.center.dy)));
  await tester.pump();
  // Let the focus request and the hardware keyboard connection settle before
  // the flow sends its first key.
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _waitForAttachedRenderBox(WidgetTester tester) async {
  for (var attempt = 0; attempt < 50; attempt++) {
    try {
      _mathBox(tester);
      return;
    } catch (_) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
  fail('The playground field did not attach its render box.');
}

Future<void> _resetField(WidgetTester tester) async {
  await _press(tester, LogicalKeyboardKey.escape);
  await _press(
    tester,
    LogicalKeyboardKey.keyA,
    modifier: LogicalKeyboardKey.control,
  );
  await _press(tester, LogicalKeyboardKey.backspace);
  _expectLatex(tester, '');
}

Future<void> _insertFraction(WidgetTester tester) async {
  await _typeCommand(tester, 'frac');
  await _press(tester, LogicalKeyboardKey.keyA);
  await _press(tester, LogicalKeyboardKey.tab);
  await _press(tester, LogicalKeyboardKey.keyB);
  _expectLatex(tester, r'\frac{a}{b}');
}

Finder _fieldScrollable(Axis axis) => find.descendant(
  of: find.byKey(mathFieldKey),
  matching: find.byWidgetPredicate(
    (widget) => widget is Scrollable && widget.axis == axis,
  ),
);

ScrollableState _fieldScrollState(WidgetTester tester, Axis axis) =>
    tester.state<ScrollableState>(_fieldScrollable(axis));

String _longSum({int terms = 120}) => List<String>.filled(terms, 'x').join('+');

Future<void> _typeLongSum(WidgetTester tester, {int terms = 120}) async {
  for (var index = 0; index < terms; index++) {
    await _press(tester, LogicalKeyboardKey.keyX);
    if (index != terms - 1) {
      await _press(
        tester,
        LogicalKeyboardKey.equal,
        shift: true,
        character: '+',
      );
    }
  }
}

/// Screen point just inside an atom in slot [slotIndex] of the live document.
Offset _atomPoint(WidgetTester tester, int slotIndex, {bool after = false}) {
  final box = _mathBox(tester);
  final atom = box.hitMap.hitBoxes.firstWhere(
    (hit) =>
        hit.position.slotPath.isNotEmpty &&
        hit.position.slotPath.last.slotIndex == slotIndex,
  );
  final dx = after ? atom.rect.right - 1 : atom.rect.left + 1;
  return box.localToGlobal(Offset(dx, atom.rect.center.dy));
}

/// Taps the field's root caret, giving it primary focus after another widget
/// (for example the read-only toggle) took focus.
Future<void> _focusField(WidgetTester tester) async {
  final box = _mathBox(tester);
  final root = box.hitMap.rootCaretRect;
  await tester.tapAt(box.localToGlobal(Offset(root.left + 2, root.center.dy)));
  await tester.pump();
  // Let the focus request and the hardware keyboard connection settle before
  // the flow sends its first key.
  await tester.pump(const Duration(milliseconds: 100));
}

/// Drives two real touch taps within the platform double-tap timeout.
Future<void> _doubleTapAt(WidgetTester tester, Offset point) async {
  await tester.tapAt(point);
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

/// Centre of a sole raw fallback, preferring its representative tagged leaf.
Offset _soleRawPoint(WidgetTester tester) {
  final box = _mathBox(tester);
  final raw = app.playgroundController!.document.root.children.single;
  // The example intentionally has no core dependency.
  final rawId = raw.id;
  final hits = box.hitMap.hitBoxes.where(
    (hit) => hit.ref.nodeId == rawId && !hit.ref.isRoot,
  );
  return hits.isEmpty
      ? box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2))
      : box.localToGlobal(hits.first.rect.center);
}

/// Centre of the sole chemistry atom, preferring its representative tagged leaf.
Offset _soleChemistryPoint(WidgetTester tester) {
  final box = _mathBox(tester);
  final chemistry = app.playgroundController!.document.root.children.single;
  final hits = box.hitMap.hitBoxes.where(
    (hit) => hit.ref.nodeId == chemistry.id && !hit.ref.isRoot,
  );
  return hits.isEmpty
      ? box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2))
      : box.localToGlobal(hits.first.rect.center);
}

/// Touch drags scroll the field. Selection starts after a long press and then
/// follows the same pointer across the formula.
Future<void> _longPressDrag(
  WidgetTester tester,
  Offset start,
  Offset target,
) async {
  final gesture = await tester.startGesture(start);
  await tester.pump(kLongPressTimeout);
  final delta = target - start;
  for (var step = 1; step <= 10; step++) {
    await gesture.moveTo(start + delta * (step / 10));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

/// Point just inside a root-level atom (an empty `slotPath`, not the root
/// placeholder itself). Used as the start of a cross-structure drag.
Offset _rootAtomPoint(WidgetTester tester) {
  final box = _mathBox(tester);
  final atom = box.hitMap.hitBoxes.firstWhere(
    (hit) => hit.position.slotPath.isEmpty && !hit.ref.isRoot,
  );
  return box.localToGlobal(Offset(atom.rect.left + 1, atom.rect.center.dy));
}

/// Point just inside the deepest tagged atom — a superscript/subscript nested
/// inside a structure (slot path length >= 2).
Offset _deepSlotPoint(WidgetTester tester) {
  final box = _mathBox(tester);
  final atom = box.hitMap.hitBoxes.firstWhere(
    (hit) => hit.position.slotPath.length >= 2,
  );
  return box.localToGlobal(Offset(atom.rect.left + 1, atom.rect.center.dy));
}

Future<void> _typeQuadratic(WidgetTester tester) async {
  await _press(tester, LogicalKeyboardKey.keyB);
  _expectLatex(tester, 'b');

  // \pm is in the full command catalogue, so it commits as a structured
  // operator SymbolNode, not a RawLatexNode.
  await _typeCommand(tester, 'pm');
  _expectLatex(tester, r'b\pm');
  final pm = app.playgroundController!.document.root.children[1];
  check(pm).isA<SymbolNode>();
  final symbol = pm as SymbolNode;
  check(symbol.value).equals(r'\pm');
  check(symbol.kind).equals(SymbolKind.operator);

  // \sqrt puts the caret in its radicand slot.
  await _typeCommand(tester, 'sqrt');
  _expectLatex(tester, r'b\pm\sqrt{}');

  await _press(tester, LogicalKeyboardKey.keyB);
  // On a US layout Shift+6 yields `^`; supply the character the OS would
  // produce so the simulated event matches a real hardware press.
  await _press(tester, LogicalKeyboardKey.digit6, shift: true, character: '^');
  await _press(tester, LogicalKeyboardKey.digit2);
  _expectLatex(tester, r'b\pm\sqrt{b^2}');
  await _press(tester, LogicalKeyboardKey.arrowRight); // leave the script
  await _press(tester, LogicalKeyboardKey.minus);
  await _press(tester, LogicalKeyboardKey.digit4);
  await _press(tester, LogicalKeyboardKey.keyA);
  await _press(tester, LogicalKeyboardKey.keyC);
  _expectLatex(tester, r'b\pm\sqrt{b^2-4ac}');

  await _press(tester, LogicalKeyboardKey.arrowRight); // leave the radicand
  await _press(tester, LogicalKeyboardKey.slash); // smart fraction
  // `\pm` is a binary operator, so it ends the term. Only the
  // radical is wrapped, leaving the leading `b\pm` before the fraction.
  _expectLatex(tester, r'b\pm\frac{\sqrt{b^2-4ac}}{}');

  await _press(tester, LogicalKeyboardKey.digit2);
  await _press(tester, LogicalKeyboardKey.keyA);
  _expectLatex(tester, r'b\pm\frac{\sqrt{b^2-4ac}}{2a}');

  // Put the leading minus at the very start of the numerator.
  await _press(tester, LogicalKeyboardKey.home);
  await _press(tester, LogicalKeyboardKey.arrowLeft);
  await _press(tester, LogicalKeyboardKey.home);
  await _press(tester, LogicalKeyboardKey.minus);
  _expectLatex(tester, r'b\pm\frac{-\sqrt{b^2-4ac}}{2a}');
}

/// Registers one integration flow.
///
/// Semantics stay enabled on every platform. The earlier web assert
/// came from the field's own `isTextField` + `TextInputType.none` combination,
/// which is now handled by the semantic bridge; disabling semantics in tests
/// only hid the bug.
void _flow(String description, WidgetTesterCallback body) =>
    testWidgets(description, (tester) async {
      try {
        await body(tester);
      } catch (error, stack) {
        _flowResults.add('FAIL $description: $error\n$stack');
        rethrow;
      }
      _flowResults.add('PASS $description');
    });

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  _flow('types the quadratic formula with smart input', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _typeQuadratic(tester);
  });

  _flow('tap to place the caret and long-press drag-select a fraction', (
    tester,
  ) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _insertFraction(tester);

    // First a tap places a collapsed caret at the leading atom.
    await tester.tapAt(_atomPoint(tester, 0));
    await tester.pump();
    await tester.pump();
    check(_readout(tester, caretKey)).contains('#0');
    check(_readout(tester, selectionKey)).contains('collapsed=true');

    // Then a real touch long-press drag from the tapped atom to the far end
    // of the fraction selects the whole structure through LCA normalization.
    // No Shift+Arrow or selection-handle drag is used.
    await _longPressDrag(
      tester,
      _atomPoint(tester, 0),
      _atomPoint(tester, 1, after: true),
    );

    final selection = _readout(tester, selectionKey);
    check(selection).contains('collapsed=false');
    check(selection).contains(r'selected=\frac{a}{b}');
    _expectLatex(tester, r'\frac{a}{b}');
  });

  _flow('Up and Down move between numerator and denominator', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _insertFraction(tester);

    check(_readout(tester, caretKey)).contains('#1');
    await _press(tester, LogicalKeyboardKey.arrowUp);
    check(_readout(tester, caretKey)).contains('#0');
    await _press(tester, LogicalKeyboardKey.arrowDown);
    check(_readout(tester, caretKey)).contains('#1');
    _expectLatex(tester, r'\frac{a}{b}');
  });

  _flow('undo and redo restore the LaTeX', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    await _press(tester, LogicalKeyboardKey.keyX);
    _expectLatex(tester, 'x');
    await _press(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.control,
    );
    _expectLatex(tester, '');
    await _press(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.control,
    );
    _expectLatex(tester, 'x');
  });

  _flow('backslash command mode inserts \\alpha', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    await _typeCommand(tester, 'alpha');
    _expectLatex(tester, r'\alpha');
  });

  _flow('inserts a matrix from the virtual keyboard', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);
    // Gives every key a semantic label and a stable key. Keys
    // keep the gesture independent of semantics-tree plumbing on desktop.
    await tester.tap(find.byKey(const Key('math-key-123.page-fx')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('math-key-fx.pmatrix')));
    await tester.pump();

    // A template key inserts EMPTY cells and leaves the caret
    // in the first one, so the user can type straight into the matrix.
    final latex = _readout(tester, latexKey);
    check(latex).equals(r'\begin{pmatrix}&\\&\end{pmatrix}');
    check(_readout(tester, caretKey)).contains('#0');
  });

  _flow('reads back the expected LaTeX from the readout', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _typeQuadratic(tester);

    final text = tester.widget<Text>(find.byKey(latexKey)).data;
    check(text).equals(r'b\pm\frac{-\sqrt{b^2-4ac}}{2a}');
  });

  _flow('soft wrap lays out, scrolls and returns to the single-line path', (
    tester,
  ) async {
    final previousSize = tester.view.physicalSize;
    final previousDevicePixelRatio = tester.view.devicePixelRatio;
    tester.view
      ..physicalSize = const Size(420, 720)
      ..devicePixelRatio = 1;
    addTearDown(() {
      tester.view
        ..physicalSize = previousSize
        ..devicePixelRatio = previousDevicePixelRatio;
    });

    await _launchApp(tester);
    await _resetField(tester);

    var box = _mathBox(tester);
    check(box.softWrap).isFalse;
    check(box.hitMap.lines.length).equals(1);
    check(_fieldScrollable(Axis.vertical).evaluate()).isEmpty;

    await tester.tap(find.byKey(softWrapToggleKey));
    await tester.pump();
    await tester.pump();
    await _focusField(tester);

    box = _mathBox(tester);
    check(box.softWrap).isTrue;
    check(box.hitMap.lines.length).equals(1);

    final expected = _longSum();
    await _typeLongSum(tester);
    _expectLatex(tester, expected);
    await tester.pump();
    await tester.pump();

    final horizontal = _fieldScrollState(tester, Axis.horizontal);
    final vertical = _fieldScrollState(tester, Axis.vertical);
    check(box.hitMap.lines.length).isGreaterThan(1);
    check(box.hitMap.lines.last.rect.top)
        .isGreaterThan(box.hitMap.lines.first.rect.top);
    check(horizontal.position.maxScrollExtent).isCloseTo(0, 0.01);
    check(vertical.position.maxScrollExtent).isGreaterThan(0);
    check(vertical.position.pixels).isGreaterThan(0);
    debugPrint(
      'SOFT_WRAP wrapped: lines=${box.hitMap.lines.length} '
      'horizontalOverflow=${horizontal.position.maxScrollExtent.toStringAsFixed(1)} '
      'verticalScroll=${vertical.position.maxScrollExtent.toStringAsFixed(1)}',
    );

    final endOffset = app.playgroundController!.selection.extent.offset;
    final endLine = box.hitMap.lineForCaret(
      app.playgroundController!.selection.extent,
    );
    await _press(tester, LogicalKeyboardKey.arrowUp);
    final upperOffset = app.playgroundController!.selection.extent.offset;
    final upperLine = box.hitMap.lineForCaret(
      app.playgroundController!.selection.extent,
    );
    check(upperOffset).isLessThan(endOffset);
    check(upperLine).isLessThan(endLine);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    check(box.hitMap.lineForCaret(app.playgroundController!.selection.extent))
        .isGreaterThan(upperLine);
    _expectLatex(tester, expected);

    await _press(tester, LogicalKeyboardKey.home);
    check(vertical.position.pixels).isCloseTo(0, 0.5);
    await _press(tester, LogicalKeyboardKey.end);
    check(vertical.position.pixels).isGreaterThan(0);
    final caretLocal = box.hitMap.caretRect(
      app.playgroundController!.selection.extent,
    );
    final caret = Rect.fromPoints(
      box.localToGlobal(caretLocal.topLeft),
      box.localToGlobal(caretLocal.bottomRight),
    );
    final viewport = tester.getRect(_fieldScrollable(Axis.vertical));
    check(caret.top).isGreaterThan(viewport.top - 1);
    check(caret.bottom).isLessThan(viewport.bottom + 1);

    // Dismiss the keyboard overlay before tapping the narrow toolbar.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.ensureVisible(find.byKey(softWrapToggleKey));
    await tester.pump();
    await tester.tap(find.byKey(softWrapToggleKey));
    await tester.pump();
    await tester.pump();

    box = _mathBox(tester);
    check(box.softWrap).isFalse;
    check(box.hitMap.lines.length).equals(1);
    check(_fieldScrollable(Axis.vertical).evaluate()).isEmpty;
    final unwrappedHorizontal = _fieldScrollState(tester, Axis.horizontal);
    check(unwrappedHorizontal.position.maxScrollExtent).isGreaterThan(0);
    debugPrint(
      'SOFT_WRAP single-line: lines=${box.hitMap.lines.length} '
      'horizontalOverflow=${unwrappedHorizontal.position.maxScrollExtent.toStringAsFixed(1)}',
    );
    _expectLatex(tester, expected);

    await _focusField(tester);
    await _press(tester, LogicalKeyboardKey.end);
    check(unwrappedHorizontal.position.pixels).isGreaterThan(0);
  });

  // --- More flows (all actions are user-level taps/drags/key events) --------

  _flow('double-tap selects the enclosing structure', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _insertFraction(tester);

    // Let any tap recorded during launch fall outside the 300 ms window so the
    // first tap below is unambiguously a single tap.
    await tester.pump(const Duration(milliseconds: 400));

    final point = _atomPoint(tester, 0); // the `a` inside the numerator
    await tester.tapAt(point);
    check(_readout(tester, selectionKey)).contains('collapsed=true');
    await tester.tapAt(point);
    await tester.pump();
    await tester.pump();
    final selection = _readout(tester, selectionKey);
    check(selection).contains('collapsed=false');
    check(selection).contains(r'selected=\frac{a}{b}');
  });

  _flow('double-tap edits raw LaTeX source with atomic undo and cancel', (
    tester,
  ) async {
    await _launchApp(tester);
    await _resetField(tester);
    await _typeCommand(tester, 'zzz');
    _expectLatex(tester, r'\zzz');
    check(app.playgroundController!.document.root.children.single)
        .isA<RawLatexNode>();

    await tester.pump(const Duration(milliseconds: 400));
    await _doubleTapAt(tester, _soleRawPoint(tester));
    await _press(tester, LogicalKeyboardKey.keyX);
    await _press(tester, LogicalKeyboardKey.escape);
    _expectLatex(tester, r'\zzz');

    await tester.pump(const Duration(milliseconds: 400));
    await _doubleTapAt(tester, _soleRawPoint(tester));
    await _press(tester, LogicalKeyboardKey.backslash);
    for (final letter in 'frac'.split('')) {
      await _press(tester, _letters[letter]!);
    }
    await _press(tester, LogicalKeyboardKey.bracketLeft, shift: true);
    await _press(tester, LogicalKeyboardKey.keyA);
    await _press(tester, LogicalKeyboardKey.bracketRight, shift: true);
    await _press(tester, LogicalKeyboardKey.bracketLeft, shift: true);
    await _press(tester, LogicalKeyboardKey.keyB);
    await _press(tester, LogicalKeyboardKey.bracketRight, shift: true);
    await _press(tester, LogicalKeyboardKey.enter);
    _expectLatex(tester, r'\frac{a}{b}');

    await _press(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.control,
    );
    _expectLatex(tester, r'\zzz');
    check(_readout(tester, selectionKey)).contains(r'selected=\zzz');
    await _press(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.control,
    );
    _expectLatex(tester, r'\frac{a}{b}');
  });

  _flow('loads chemistry and commits a small hardware source edit', (
    tester,
  ) async {
    await _launchApp(tester);
    await tester.tap(find.byKey(loadChemistryKey));
    await tester.pump();
    await tester.pump();
    _expectLatex(tester, _chemistryReaction);
    check(app.playgroundController!.document.root.children.single)
        .isA<ChemistryNode>();

    await _focusField(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await _doubleTapAt(tester, _soleChemistryPoint(tester));
    check(_readout(tester, selectionKey)).contains('collapsed=false');
    check(_readout(tester, selectionKey)).contains('#0');
    check(_readout(tester, selectionKey)).contains('2H2O');

    // The source buffer starts fully selected. Move to the leading coefficient,
    // delete its `2`, insert `3`, and commit with the real hardware Enter key.
    await _press(tester, LogicalKeyboardKey.home);
    for (var i = 0; i < 4; i++) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
    }
    await _press(tester, LogicalKeyboardKey.delete);
    await _press(tester, LogicalKeyboardKey.digit3);
    await _press(tester, LogicalKeyboardKey.enter);

    _expectLatex(tester, _editedChemistryReaction);
    check(app.playgroundController!.document.root.children.single)
        .isA<ChemistryNode>();
  });

  _flow('long-press drag across a nested root and script selects the LCA', (
    tester,
  ) async {
    await _launchApp(tester);
    await _resetField(tester);

    // `abc\sqrt{b^2}`: a root whose radicand holds a script. The leading root
    // atoms give the long-press drag room to start before the radical, so the
    // drag genuinely crosses the root boundary as well as the script one.
    await _press(tester, _letters['a']!);
    await _press(tester, _letters['b']!);
    await _press(tester, _letters['c']!);
    await _typeCommand(tester, 'sqrt');
    await _press(tester, LogicalKeyboardKey.keyB);
    // On a US layout Shift+6 yields `^`; supply the character the OS would
    // produce so the simulated event matches a real hardware press.
    await _press(
      tester,
      LogicalKeyboardKey.digit6,
      shift: true,
      character: '^',
    );
    await _press(tester, LogicalKeyboardKey.digit2);
    _expectLatex(tester, r'abc\sqrt{b^2}');

    // A real touch long-press drag from a root-level atom into the script's
    // exponent. Crossing both slot boundaries must promote the selection to
    // its LCA.
    await _longPressDrag(
      tester,
      _rootAtomPoint(tester),
      _deepSlotPoint(tester),
    );

    final selection = _readout(tester, selectionKey);
    check(selection).contains('collapsed=false');
    // The drag crosses out of a root into a script; LCA normalization lifts
    // both ends to the shared slot, selecting the `b^2` sub-structure.
    check(selection).contains('b^2');
    _expectLatex(tester, r'abc\sqrt{b^2}');
  });

  _flow('arrow keys pick the 2nd command suggestion', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    // Open the buffer and leave it uncommitted.
    await _press(tester, LogicalKeyboardKey.backslash);
    await _press(tester, _letters['s']!);
    await _press(tester, _letters['i']!);

    final popover = find.byType(CommandPopover);
    expect(popover, findsOneWidget);
    final suggestions = tester
        .widgetList<Text>(
          find.descendant(of: popover, matching: find.byType(Text)),
        )
        .map((text) => text.data ?? '')
        .toList();
    check(suggestions.length >= 2).isTrue;
    final second = suggestions[1];

    // Down highlights the second row; Space commits the highlighted row.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    final selected = tester
        .widgetList<Semantics>(
          find.descendant(of: popover, matching: find.byType(Semantics)),
        )
        .where((semantics) => semantics.properties.selected == true)
        .map((semantics) => semantics.properties.label)
        .toList();
    check(selected.length).equals(1);
    check(selected.single).equals('Insert $second');

    await _press(tester, LogicalKeyboardKey.space);
    _expectLatex(tester, second);
  });

  _flow('readOnly blocks typing and paste', (tester) async {
    // Headless Chrome has no OS clipboard permission, so stand in for the
    // platform clipboard service. The flow still copies and pastes through the
    // real Ctrl+C / Ctrl+V key events.
    String? platformClipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        platformClipboard =
            (call.arguments as Map<String, dynamic>)['text'] as String?;
      } else if (call.method == 'Clipboard.getData') {
        return platformClipboard == null
            ? null
            : <String, dynamic>{'text': platformClipboard};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await _launchApp(tester);
    await _resetField(tester);

    // Seed the document with `x` and copy it through the real clipboard keys.
    await _press(tester, LogicalKeyboardKey.keyX);
    _expectLatex(tester, 'x');
    await _press(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.control,
    );
    await _press(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.control,
    );
    await tester.pump();

    // Prove the paste path works before gating it: clear, then Ctrl+V.
    await _press(tester, LogicalKeyboardKey.backspace);
    _expectLatex(tester, '');
    await _press(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.control,
    );
    await tester.pump();
    await tester.pump();
    _expectLatex(tester, 'x');

    // Toggle read-only through the toolbar button, then refocus the field.
    await tester.tap(find.byKey(readOnlyToggleKey));
    await tester.pump();
    check(_readout(tester, readOnlyKey)).contains('readOnly=true');
    await _focusField(tester);

    await _press(tester, LogicalKeyboardKey.keyA);
    await _press(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.control,
    );
    await tester.pump();
    await tester.pump();
    _expectLatex(tester, 'x'); // neither typing nor paste changed it

    // Turning it back off proves the block came from readOnly, not a dead
    // input pipeline.
    await tester.tap(find.byKey(readOnlyToggleKey));
    await tester.pump();
    check(_readout(tester, readOnlyKey)).contains('readOnly=false');
    await _focusField(tester);
    await _press(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.control,
    );
    await _press(tester, LogicalKeyboardKey.keyB);
    _expectLatex(tester, 'b');
  });

  _flow('(a+b)/ keeps the delimiter group in the numerator', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    await _press(
      tester,
      LogicalKeyboardKey.digit9,
      shift: true,
      character: '(',
    );
    await _press(tester, _letters['a']!);
    await _press(tester, LogicalKeyboardKey.equal, shift: true, character: '+');
    await _press(tester, _letters['b']!);
    await _press(
      tester,
      LogicalKeyboardKey.digit0,
      shift: true,
      character: ')',
    );
    _expectLatex(tester, r'\left(a+b\right)');

    await _press(tester, LogicalKeyboardKey.slash);
    _expectLatex(tester, r'\frac{\left(a+b\right)}{}');
  });

  _flow('evaluates and marks the node that failed', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    await _press(tester, LogicalKeyboardKey.digit2);
    await _press(tester, LogicalKeyboardKey.equal, shift: true, character: '+');
    await _press(tester, LogicalKeyboardKey.digit3);
    await _press(tester, LogicalKeyboardKey.equal, shift: true, character: '+');
    await tester.tap(find.byKey(evaluateKey));
    await tester.pump();

    // A trailing operator is a positioned converter failure: the error marks
    // the operator node, and the field paints it.
    check(_readout(tester, evaluationKey))
        .equals('Complete both sides of the operator.');
    check(app.playgroundController!.errorNodeIds).isNotEmpty;
    final box = _mathBox(tester);
    check(box.debugErrorRects).isNotEmpty;

    // Editing clears the stale mark and its readout.
    await _focusField(tester);
    await _press(tester, LogicalKeyboardKey.end);
    await _press(tester, LogicalKeyboardKey.backspace);
    check(app.playgroundController!.errorNodeIds).isEmpty;
    check(_readout(tester, evaluationKey)).equals('');

    await tester.tap(find.byKey(evaluateKey));
    await tester.pump();
    check(_readout(tester, evaluationKey)).equals('= 5');
    check(app.playgroundController!.errorNodeIds).isEmpty;

    // An unbound variable fails during evaluation; the adapter maps the name
    // back to its neutral node id, so the variable itself is marked.
    await _focusField(tester);
    await _resetField(tester);
    await _press(tester, _letters['x']!);
    await _press(tester, LogicalKeyboardKey.equal, shift: true, character: '+');
    await _press(tester, LogicalKeyboardKey.digit1);
    await tester.tap(find.byKey(evaluateKey));
    await tester.pump();
    check(_readout(tester, evaluationKey)).contains('Variable not bound');
    final variableIds = app.playgroundController!.errorNodeIds;
    check(variableIds).isNotEmpty;
    final errorBox = _mathBox(tester);
    check(errorBox.debugErrorRects).isNotEmpty;
  });

  _flow('virtual-keyboard Power key fills its placeholder', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    // The 123 page's Power key.
    await tester.tap(find.byKey(const Key('math-key-123.power')));
    await tester.pump();
    _expectLatex(tester, r'{}^{}');
    check(_readout(tester, caretKey)).contains('#0');

    // The caret is already inside the empty exponent; typing fills it.
    await _press(tester, LogicalKeyboardKey.digit7);
    _expectLatex(tester, r'{}^7');
  });

  _flow('virtual Remove row key deletes the caret row', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    // The f(x) page's parenthesized-matrix key.
    await tester.tap(find.byKey(const Key('math-key-123.page-fx')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('math-key-fx.pmatrix')));
    await tester.pump();
    // The key inserts an empty 2x2 grid (no placeholder letters).
    _expectLatex(tester, r'\begin{pmatrix}&\\&\end{pmatrix}');

    // Refocus the field, jump to the root end, then step left into the
    // matrix's last cell. Linear navigation enters slots, so the caret ends
    // up inside the grid.
    await _focusField(tester);
    await _press(tester, LogicalKeyboardKey.end);
    await _press(tester, LogicalKeyboardKey.arrowLeft);
    check(_readout(tester, caretKey)).contains('#');

    // The f(x) page's "Remove row" key. It deletes the caret's
    // row (the second one), leaving the first. The matrix key went back to
    // the digits, so open f(x) again.
    await tester.tap(find.byKey(const Key('math-key-123.page-fx')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('math-key-fx.row-remove')));
    await tester.pump();
    final latex = _readout(tester, latexKey);
    check(latex).equals(r'\begin{pmatrix}&\end{pmatrix}');
  });

  _flow('virtual keys type x, \\alpha and a \\text{} word', (tester) async {
    await _launchApp(tester);
    await _resetField(tester);

    Future<void> virtual(Key key) async {
      await tester.tap(find.byKey(key));
      await tester.pump();
      await tester.pump();
    }

    // The letters page's `x` key.
    await virtual(const Key('math-key-123.page-abc'));
    await virtual(const Key('math-key-abc.x'));
    _expectLatex(tester, 'x');

    // The f(x) page's `\` key opens a command buffer and shows the letters;
    // they extend it and Enter commits it to a structured `\alpha`.
    await virtual(const Key('math-key-abc.page-fx'));
    await virtual(const Key('math-key-fx.command'));
    for (final letter in <Key>[
      Key('math-key-abc.a'), // a
      Key('math-key-abc.l'), // l
      Key('math-key-abc.p'), // p
      Key('math-key-abc.h'), // h
      Key('math-key-abc.a'), // a
    ]) {
      await virtual(letter);
    }
    await virtual(const Key('math-key-abc.enter')); // Enter
    _expectLatex(tester, r'x\alpha');

    // The Aa key shows the regular keyboard. Its letters and the hardware keys
    // type into the same `\text{}` body, and `√x` goes back to math.
    await virtual(const Key('math-key-abc.text'));
    await virtual(const Key('math-text-key-a'));
    await virtual(const Key('math-text-key-b'));
    await _press(tester, _letters['c']!);
    _expectLatex(tester, r'x\alpha\text{abc}');
    await virtual(const Key('math-text-key-math'));
    await virtual(const Key('math-key-abc.page-123'));
    await virtual(const Key('math-key-123.digit-7'));
    _expectLatex(tester, r'x\alpha\text{abc}7');
  });

  _flow('expression list drives three rows and stays keyboard-open', (
    tester,
  ) async {
    await _launchApp(tester);
    await _resetField(tester);

    Future<void> focusRow(int row) async {
      final finder = find.byKey(Key('expression-row-$row'));
      await tester.ensureVisible(finder);
      await tester.pump();
      await tester.tap(finder);
      await tester.pump();
      await tester.pump();
    }

    String expressionReadout() =>
        _readout(tester, const Key('expression-list-readout'));

    await focusRow(0);
    await _press(tester, _letters['x']!);
    check(expressionReadout().split(' | ').first).equals('x');
    expect(find.byType(MathKeyboard), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    check(find.byKey(const Key('expression-row-1')).evaluate()).isNotEmpty;
    await _press(tester, _letters['y']!);
    check(expressionReadout().split(' | ')[1]).equals('y');
    expect(find.byType(MathKeyboard), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, _letters['z']!);
    check(expressionReadout().split(' | ')[2]).equals('z');

    await _press(tester, LogicalKeyboardKey.arrowUp);
    await _press(tester, LogicalKeyboardKey.equal, shift: true);
    check(expressionReadout().split(' | ')[1]).equals('y+');

    // Clear the third row, then Backspace in the empty field asks the host
    // to delete that row. Two rows remain and focus returns to the second.
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.control,
    );
    await _press(tester, LogicalKeyboardKey.backspace);
    await _press(tester, LogicalKeyboardKey.backspace);
    await tester.pump();
    check(expressionReadout().split(' | ').length).equals(2);
    check(find.byKey(const Key('expression-row-2')).evaluate()).isEmpty;
    expect(find.byType(MathKeyboard), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.enter);
    check(_readout(tester, const Key('expression-submit-readout')))
        .equals('lastSubmitted=y+');
  });

  _flow('many fields mount, fling, focus and type within budget', (
    tester,
  ) async {
    await _launchApp(tester);

    final rssBefore = memory.readResidentBytes();
    final mount = Stopwatch()..start();
    await tester.pumpWidget(const ManyFieldsApp());
    await tester.pump();
    mount.stop();
    final mountMicros = mount.elapsedMicroseconds;
    check(find.byKey(const Key('many-fields-list')).evaluate()).isNotEmpty;

    final binding = IntegrationTestWidgetsFlutterBinding.instance;

    // Warm the pipeline once (first-scroll layout and any shader work) so the
    // measured fling is the steady-state list, not cold-start noise.
    await tester.fling(
      find.byKey(const Key('many-fields-list')),
      const Offset(0, -600),
      3000,
    );
    await tester.pumpAndSettle();

    final timings = <FrameTiming>[];
    void collect(List<FrameTiming> frames) => timings.addAll(frames);
    binding.addTimingsCallback(collect);
    await tester.fling(
      find.byKey(const Key('many-fields-list')),
      const Offset(0, -600),
      3000,
    );
    await tester.pumpAndSettle();
    await tester.pump();
    binding.removeTimingsCallback(collect);

    var buildSamples = <int>[
      for (final timing in timings) timing.buildDuration.inMicroseconds,
    ];
    var totalSamples = <int>[
      for (final timing in timings) timing.totalSpan.inMicroseconds,
    ];
    // Web engines do not always report FrameTiming; time scripted frames with
    // a wall clock instead so the metric exists on every target.
    if (buildSamples.isEmpty) {
      buildSamples = <int>[];
      totalSamples = <int>[];
      for (var i = 0; i < 20; i++) {
        await tester.drag(
          find.byKey(const Key('many-fields-list')),
          const Offset(0, -40),
        );
        final frame = Stopwatch()..start();
        await tester.pump();
        frame.stop();
        buildSamples.add(frame.elapsedMicroseconds);
        totalSamples.add(frame.elapsedMicroseconds);
      }
    }

    // Jump to the middle row; the fling may have left the list past it.
    final listState = tester.state<ScrollableState>(
      find.byType(Scrollable).first,
    );
    listState.position.jumpTo(50 * 64);
    await tester.pump();
    await tester.pump();
    final target = find.byKey(const Key('many-field-50'));
    check(target.evaluate()).isNotEmpty;
    final focus = Stopwatch()..start();
    await tester.tap(target);
    await tester.pump();
    focus.stop();
    final focusMicros = focus.elapsedMicroseconds;
    check(_readout(tester, const Key('many-fields-focused')))
        .equals('focused=50');

    // Type at the end of the restored expression, not wherever the tap
    // landed; this is the steady-state calculator edit.
    final typingController = tester.widget<MathField>(target).controller!;
    typingController.selection = MathSelection.collapsed(
      MathPosition(offset: typingController.document.root.length),
    );
    await tester.pump();

    final typing = <int>[];
    for (var i = 0; i < 20; i++) {
      final key = Stopwatch()..start();
      await tester.sendKeyEvent(
        _letters['x']!,
        character: 'x',
        physicalKey: PhysicalKeyboardKey.keyX,
      );
      await tester.pump();
      key.stop();
      typing.add(key.elapsedMicroseconds);
    }
    final rssAfter = memory.readResidentBytes();

    int percentile(List<int> values, int percent) {
      final sorted = List<int>.from(values)..sort();
      final index = ((sorted.length - 1) * percent / 100).round();
      return sorted[index];
    }

    final report = <String, Object?>{
      'fields': manyFieldsCount,
      'coldMountMs': mountMicros / 1000,
      'flingFrames': buildSamples.length,
      'flingBuildP95Ms': percentile(buildSamples, 95) / 1000,
      'flingBuildP99Ms': percentile(buildSamples, 99) / 1000,
      'flingTotalP95Ms': percentile(totalSamples, 95) / 1000,
      'flingTotalP99Ms': percentile(totalSamples, 99) / 1000,
      'focusMs': focusMicros / 1000,
      'typingP50Ms': percentile(typing, 50) / 1000,
      'typingP95Ms': percentile(typing, 95) / 1000,
      'rssBeforeMb': rssBefore == null ? null : rssBefore / (1024 * 1024),
      'rssAfterMb': rssAfter == null ? null : rssAfter / (1024 * 1024),
    };
    final data = binding.reportData ??= <String, dynamic>{};
    final bench =
        (data['bench'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    bench['manyFields'] = report;
    data['bench'] = bench;
    if (!kIsWeb) {
      debugPrint('BENCH manyFields ${jsonEncode(report)}');
    }

    // Debug-mode integration adds scheduling and raster overhead: web builds
    // are unoptimized CanvasKit/Skwasm JS. These gates catch a catastrophic regression on the
    // real targets.
    final mountBudget = kIsWeb ? 3000000 : 2000000;
    final focusBudget = kIsWeb ? 1000000 : 500000;
    final typingBudget = kIsWeb ? 120000 : 33000;
    final flingP95Budget = kIsWeb ? 250000 : 100000;
    final flingP99Budget = kIsWeb ? 400000 : 200000;
    check(mountMicros).isLessThan(mountBudget);
    check(focusMicros).isLessThan(focusBudget);
    check(percentile(typing, 95)).isLessThan(typingBudget);
    check(percentile(buildSamples, 95)).isLessThan(flingP95Budget);
    check(percentile(buildSamples, 99)).isLessThan(flingP99Budget);
  });

  // Hand the flow results to `flutter drive` through reportData, and
  // print them here too when the tool runs the suite without a driver (Linux).
  // On the web these lines would land in the browser console only; the host
  // driver prints the same entries from reportData.
  tearDownAll(() {
    final flows = List<String>.from(_flowResults);
    final binding = IntegrationTestWidgetsFlutterBinding.instance;
    binding.reportData ??= <String, dynamic>{};
    binding.reportData!['flows'] = flows;
    if (!kIsWeb) {
      for (final entry in flows) {
        debugPrint('FLOW $entry');
      }
    }
  });
}
