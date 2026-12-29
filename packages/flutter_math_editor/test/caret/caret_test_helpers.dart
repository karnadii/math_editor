/// Shared helpers for the caret-geometry tests.
///
/// These helpers drive a real [MathField] through hardware key events so the
/// tests exercise the same lowering, layout and hit-map path as a user. They
/// are owned by this test folder; no probe code is imported.
library;

import 'dart:math';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// Maps a one-character keystroke to its logical key.
const Map<String, LogicalKeyboardKey> caretKeys = <String, LogicalKeyboardKey>{
  '0': LogicalKeyboardKey.digit0,
  '1': LogicalKeyboardKey.digit1,
  '2': LogicalKeyboardKey.digit2,
  '3': LogicalKeyboardKey.digit3,
  '5': LogicalKeyboardKey.digit5,
  'a': LogicalKeyboardKey.keyA,
  'b': LogicalKeyboardKey.keyB,
  'c': LogicalKeyboardKey.keyC,
  'x': LogicalKeyboardKey.keyX,
  'y': LogicalKeyboardKey.keyY,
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

/// Sends a keystroke sequence. `<` `>` `U` `D` `#` are arrows/Backspace;
/// every other character is typed with its [caretKeys] mapping.
Future<void> pressKeys(WidgetTester tester, String sequence) async {
  for (final c in sequence.split('')) {
    switch (c) {
      case '<':
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      case '>':
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      case 'U':
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      case 'D':
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      case '#':
        await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      default:
        await tester.sendKeyEvent(caretKeys[c]!, character: c);
    }
    await tester.pump();
  }
}

/// Pumps a focused field and returns its controller and render box.
Future<(MathEditingController, RenderMathEditableBox)> pumpCaretField(
  WidgetTester tester, {
  String? latex,
  double width = 600,
  double? fontSize,
  MathKeyboardType keyboardType = MathKeyboardType.none,
}) async {
  final controller = MathEditingController(initialLatex: latex);
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: keyboardType,
              style: fontSize == null
                  ? null
                  : MathFieldStyle(fontSize: fontSize),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  final box = tester.renderObject<RenderMathEditableBox>(
    find.descendant(
      of: find.byType(MathField),
      matching: find.byType(RenderMathEditable),
    ),
  );
  return (controller, box);
}

/// The caret rect at [controller]'s extent.
Rect caretAt(MathEditingController controller, RenderMathEditableBox box) =>
    box.hitMap.caretRect(controller.selection.extent);

/// Right edge of every painted atom (the visible end of the content).
double contentRight(RenderMathEditableBox box) =>
    box.hitMap.hitBoxes.map((hit) => hit.rect.right).reduce(max);

/// Every caret position of [document] in traversal order.
///
/// Mirrors core's `allCaretPositions` without importing an internal library.
List<MathPosition> enumerateCarets(MathDocument document) {
  final result = <MathPosition>[];

  void walk(MathSlot slot, List<SlotSegment> path) {
    for (var offset = 0; offset <= slot.length; offset++) {
      result.add(MathPosition(slotPath: path, offset: offset));
      if (offset >= slot.length) continue;
      final child = slot.children[offset];
      for (var i = 0; i < child.slots.length; i++) {
        walk(child.slots[i], <SlotSegment>[...path, SlotSegment(child.id, i)]);
      }
    }
  }

  walk(document.root, const <SlotSegment>[]);
  return result;
}
