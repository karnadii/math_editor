/// User-level regressions for the system-keyboard / IME bridge.
///
/// Every IME step is applied to the *latest* editing state sent to the platform
/// by `setEditingState`, which is how a real soft keyboard produces deltas.
/// Actions under test always go through `MathField` and `TestTextInput`;
/// virtual keys go through a real `MathKeyboard`.
library;

import 'package:checks/checks.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextRange, TextSelection;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:math_editor_core/math_editor_core.dart'
    show
        FractionNode,
        LatexCodec,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        ScriptNode,
        SlotSegment,
        SymbolNode,
        TextNode,
        mathDocumentFromLatex;

TextEditingValue _value(String text, {TextRange composing = TextRange.empty}) =>
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
      composing: composing,
    );

/// The last LaTeX mirror the field pushed to the platform.
String _platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

/// Puts the caret at [offset] inside the only `TextNode` of [controller].
Future<void> _caretInText(
  WidgetTester tester,
  MathEditingController controller, {
  int offset = 0,
}) async {
  final text = controller.document.root.children.single as TextNode;
  controller.selection = MathSelection.collapsed(
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
      offset: offset,
    ),
  );
  await tester.pump();
}

/// One real soft-keyboard keystroke: read the platform mirror, append one
/// character, and report the resulting editing value to the client.
Future<void> _softType(WidgetTester tester, String character) async {
  final next = _platformText(tester) + character;
  tester.testTextInput.updateEditingValue(_value(next));
  await tester.pump();
}

/// A full IME composition: previews are ignored, then the final text commits.
Future<void> _imeCommit(WidgetTester tester, String text) async {
  final base = _platformText(tester);
  tester.testTextInput.updateEditingValue(
    _value(
      base + text,
      composing: TextRange(start: base.length, end: base.length + text.length),
    ),
  );
  await tester.pump();
  tester.testTextInput.updateEditingValue(_value(base + text));
  await tester.pump();
}

/// A commit that arrives without any composing preview: voice input, a
/// suggestion strip, autocorrect, an emoji panel or swipe typing. The whole
/// [text] is reported as one platform value.
Future<void> _softCommit(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(_value(_platformText(tester) + text));
  await tester.pump();
}

/// Replaces the platform mirror with [text] in one delta (autocorrect).
Future<void> _softReplace(WidgetTester tester, String text) async {
  tester.testTextInput.updateEditingValue(_value(text));
  await tester.pump();
}

/// Public LaTeX must describe the same document after a round-trip.
void _checkRoundTrip(MathEditingController controller) {
  final latex = controller.latex;
  LatexCodec.decode(latex);
  final rebuilt = mathDocumentFromLatex(latex);
  check(rebuilt.equalsIgnoringIds(controller.document)).isTrue;
}

/// Every literal character the document holds, in document order.
String _literalTextOf(MathEditingController controller) {
  final buffer = StringBuffer();
  void visitSlot(MathSlot slot) {
    for (final MathNode child in slot.children) {
      if (child is SymbolNode) buffer.write(child.value);
      for (final nested in child.slots) {
        visitSlot(nested);
      }
    }
  }

  visitSlot(controller.document.root);
  return buffer.toString();
}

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

Future<FocusNode> _pumpSystemField(
  WidgetTester tester,
  MathEditingController controller, {
  MathClipboard? clipboard,
  bool withKeyboard = false,
}) async {
  final focus = FocusNode();
  final field = MathField(
    controller: controller,
    focusNode: focus,
    clipboard: clipboard,
    keyboardType: MathKeyboardType.system,
  );
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: withKeyboard
            ? Column(
                children: <Widget>[
                  field,
                  MathKeyboard(controller: controller),
                ],
              )
            : field,
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return focus;
}

Future<void> _chord(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pump();
}

void main() {
  group('soft typing after a structural edit', () {
    testWidgets('1 / 2 builds a single fraction', (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _softType(tester, '1');
      await _softType(tester, '/');
      await _softType(tester, '2');

      check(controller.latex).equals(r'\frac{1}{2}');
    });

    testWidgets('after paste, undo and a virtual key, soft x appends once', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'a');
      final clipboard = InMemoryMathClipboard(initialText: r'\frac{1}{2}');
      await _pumpSystemField(
        tester,
        controller,
        clipboard: clipboard,
        withKeyboard: true,
      );

      await _chord(tester, LogicalKeyboardKey.keyV);
      check(controller.latex).equals(r'a\frac{1}{2}');

      await _chord(tester, LogicalKeyboardKey.keyZ);
      check(controller.latex).equals('a');

      // The Fraction key now takes the `/` smart path, so it grabs the
      // preceding `a` into the numerator and leaves the caret in the
      // denominator. The IME bookkeeping under test is unchanged.
      await tester.tap(_key('Fraction'));
      await tester.pump();
      check(controller.latex).equals(r'\frac{a}{}');

      await _softType(tester, 'x');
      check(controller.latex).equals(r'\frac{a}{x}');
    });

    testWidgets('a 20-character word inside \\text{} stays exact', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{}');
      await _pumpSystemField(tester, controller);
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 0,
        ),
      );
      await tester.pump();

      const word = 'abcdefghijklmnopqrst';
      for (final character in word.split('')) {
        await _softType(tester, character);
      }
      check(controller.latex).equals(r'\text{abcdefghijklmnopqrst}');
    });
  });

  group('IME bookkeeping never deletes text', () {
    testWidgets('selection-only and unchanged updates delete nothing', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);
      await _softType(tester, 'a');
      await _softType(tester, 'b');
      check(controller.latex).equals('ab');

      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: 'ab',
          selection: const TextSelection(baseOffset: 0, extentOffset: 1),
        ),
      );
      await tester.pump();
      check(controller.latex).equals('ab');

      tester.testTextInput.updateEditingValue(_value('ab'));
      await tester.pump();
      check(controller.latex).equals('ab');
    });

    testWidgets('a cancelled composition leaves the document unchanged', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'a');
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(
        _value('an', composing: const TextRange(start: 1, end: 2)),
      );
      await tester.pump();
      check(controller.latex).equals('a');

      // The IME discards the candidate and restores the plain mirror.
      tester.testTextInput.updateEditingValue(_value('a'));
      await tester.pump();
      check(controller.latex).equals('a');
    });

    testWidgets('repeated composed characters are all kept', (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _imeCommit(tester, 'a');
      check(controller.latex).equals('a');
      await _imeCommit(tester, 'a');
      check(controller.latex).equals('aa');
      await _imeCommit(tester, 'b');
      check(controller.latex).equals('aab');
    });

    testWidgets('a commit after a virtual-key deletion inserts only the '
        'new character', (tester) async {
      final controller = MathEditingController(initialLatex: 'abcd');
      await _pumpSystemField(tester, controller, withKeyboard: true);

      for (var i = 0; i < 3; i++) {
        await tester.tap(_key('Backspace'));
        await tester.pump();
      }
      check(controller.latex).equals('a');

      await _imeCommit(tester, 'b');
      check(controller.latex).equals('ab');
    });
  });

  testWidgets('soft Space inside \\text{} inserts a space', (tester) async {
    final controller = MathEditingController(initialLatex: r'\text{ab}');
    await _pumpSystemField(tester, controller);
    final text = controller.document.root.children.single as TextNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: <SlotSegment>[SlotSegment(text.id, 0)], offset: 2),
    );
    await tester.pump();

    await _softType(tester, 'c');
    check(controller.latex).equals(r'\text{abc}');
    await _softType(tester, ' ');
    // Text-mode spaces encode as `\ ` in LaTeX.
    check(controller.latex).equals(r'\text{abc\ }');
  });

  group('IME text and double-tap parity', () {
    testWidgets('soft Space in math mode is ignored like hardware Space', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: 'ab');
      await _pumpSystemField(tester, controller);

      await _softType(tester, ' ');
      await _softType(tester, 'c');

      check(controller.latex).equals('abc');
    });

    testWidgets('IME-committed LaTeX is inserted as literal text', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _imeCommit(tester, r'\frac{1}{2}');

      check(_literalTextOf(controller)).equals(r'\frac{1}{2}');
      check(controller.document.root.children.whereType<FractionNode>())
          .isEmpty;
      check(controller.latex.contains(r'\frac{')).isFalse;
    });

    testWidgets('IME-committed LaTeX special characters stay literal', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _imeCommit(tester, '%#&_^\\');

      check(_literalTextOf(controller)).equals('%#&_^\\');
      check(controller.latex).startsWith(r'\text{');
      check(controller.document.root.children.whereType<ScriptNode>()).isEmpty;
    });

    testWidgets('double-tap timing is injectable and uses the platform '
        'timeout', (tester) async {
      var now = DateTime(2026);
      final controller = MathEditingController(initialLatex: 'ab');
      // The field sits inside the clock override so its gestures read it.
      await tester.pumpWidget(
        MaterialApp(
          home: MathFieldClock(
            now: () => now,
            child: Scaffold(body: MathField(controller: controller)),
          ),
        ),
      );
      final box = tester.renderObject<RenderMathEditableBox>(
        find.byType(RenderMathEditable),
      );
      final atom = box.hitMap.hitBoxes.firstWhere(
        (hit) =>
            !hit.ref.isRoot &&
            hit.ref.slotIndex == null &&
            hit.position.offset == 1,
      );
      final point = box.localToGlobal(atom.rect.center);

      // Inside kDoubleTapTimeout: still a double tap, the atom is selected.
      await tester.tapAt(point);
      await tester.pump();
      now = now.add(const Duration(milliseconds: 100));
      await tester.tapAt(point);
      await tester.pump();
      check(controller.selection.isCollapsed).isFalse;

      // One millisecond beyond the platform timeout: a fresh tap only moves
      // the caret. The widened 600 ms timeout would fail this assertion.
      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();
      now = now.add(kDoubleTapTimeout + const Duration(milliseconds: 1));
      await tester.tapAt(point);
      await tester.pump();
      check(controller.selection.isCollapsed).isTrue;
    });
  });

  group('literal IME commits', () {
    for (final text in <String>[
      '50%',
      'a_b',
      'x^2',
      '{x}',
      r'\alpha',
      r'\frac{1}{2}',
      '😀',
    ]) {
      testWidgets('non-composing commit ${text.codeUnits} is literal in '
          r'\text{} mode', (tester) async {
        final controller = MathEditingController(initialLatex: r'\text{}');
        await _pumpSystemField(tester, controller);
        await _caretInText(tester, controller);

        await _softCommit(tester, text);

        check(_literalTextOf(controller)).equals(text);
        check(controller.document.root.children.length).equals(1);
        check(controller.document.root.children.single).isA<TextNode>();
        _checkRoundTrip(controller);
      });

      testWidgets('non-composing commit ${text.codeUnits} is literal in math '
          'mode', (tester) async {
        final controller = MathEditingController();
        await _pumpSystemField(tester, controller);

        await _softCommit(tester, text);

        check(_literalTextOf(controller)).equals(text);
        check(controller.document.root.children.whereType<FractionNode>())
            .isEmpty;
        check(controller.document.root.children.whereType<ScriptNode>())
            .isEmpty;
        check(controller.latex.contains(r'\frac')).isFalse;
        check(controller.latex.contains(r'\alpha')).isFalse;
        _checkRoundTrip(controller);
      });
    }

    testWidgets('a non-composing word is appended inside the current '
        'TextNode', (tester) async {
      final controller = MathEditingController(initialLatex: r'\text{q}');
      await _pumpSystemField(tester, controller);
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 1,
        ),
      );
      await tester.pump();

      await _softCommit(tester, 'hello world');

      check(controller.latex).equals(r'\text{qhello\ world}');
      check(controller.document.root.children.length).equals(1);
      check(controller.document.root.children.single).isA<TextNode>();
      _checkRoundTrip(controller);
    });

    testWidgets('single-character commits keep hardware smart input', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _softType(tester, 'x');
      await _softType(tester, '/');
      check(controller.latex).equals(r'\frac{x}{}');
      check(controller.document.root.children.single).isA<FractionNode>();

      await _softType(tester, '^');
      check(controller.latex).contains('^');

      await _softType(tester, '(');
      check(controller.latex).contains(r'\left(');
      _checkRoundTrip(controller);
    });

    testWidgets('a grapheme is one character even with several code units', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _softCommit(tester, '😀e\u0301');

      // Two graphemes, not four UTF-16 code units or three runes. KaTeX
      // cannot re-parse a combined accent as a text symbol, so the
      // round trip is only asserted for the emoji repro above.
      check(controller.document.root.children.length).equals(2);
      check(_literalTextOf(controller)).equals('😀e\u0301');
    });

    testWidgets('a replacement delta deletes the old run as well as '
        'inserting the new one', (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      for (final character in 'abc+de'.split('')) {
        await _softType(tester, character);
      }
      check(controller.latex).equals('abc+de');

      await _softReplace(tester, 'abc+dx');
      check(controller.latex).equals('abc+dx');
      _checkRoundTrip(controller);
    });

    testWidgets('a composed word replaced by another keeps only the new '
        'word', (tester) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      await _imeCommit(tester, 'ab');
      check(controller.latex).equals('ab');

      await _softReplace(tester, 'hello');
      check(controller.latex).equals('hello');
      _checkRoundTrip(controller);
    });
  });
}
