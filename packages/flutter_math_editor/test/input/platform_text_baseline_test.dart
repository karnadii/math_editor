/// The soft-keyboard diff baseline must be the exact
/// value last exchanged with the platform, and replacement/platform-caret
/// edits must land at the right position.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment, TextNode;

TextEditingValue _value(String text, {int? caret}) => TextEditingValue(
  text: text,
  selection: TextSelection.collapsed(offset: caret ?? text.length),
);

String _platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

Future<void> _pumpSystemField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

Future<void> _softType(WidgetTester tester, String character) async {
  final next = _platformText(tester) + character;
  tester.testTextInput.updateEditingValue(_value(next));
  await tester.pump();
}

void main() {
  group('replacement deltas', () {
    testWidgets(r'\text{teh} -> \text{the} keeps the trailing brace', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{teh}');
      await _pumpSystemField(tester, controller);
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 3,
        ),
      );
      await tester.pump();

      // The caret is inside the text body, so the platform mirror is the
      // scoped plain body (`the`), not the whole-document `\text{the}`.
      tester.testTextInput.updateEditingValue(_value('the', caret: 3));
      await tester.pump();

      check(controller.latex).equals(r'\text{the}');
    });

    testWidgets('a platform caret inside a text node edits at that caret', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{ab}');
      await _pumpSystemField(tester, controller);
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 2,
        ),
      );
      await tester.pump();

      // The scoped plain-body mirror inserts 'X' at the body end (offset 2).
      tester.testTextInput.updateEditingValue(_value('abX', caret: 3));
      await tester.pump();

      check(controller.latex).equals(r'\text{abX}');
    });

    testWidgets('an unmappable math-mode platform offset is ignored safely', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      for (final character in 'ab+cd'.split('')) {
        await _softType(tester, character);
      }
      check(controller.latex).equals('ab+cd');

      // A mid-mirror replacement cannot be mapped to an AST position: the
      // safe behaviour is to keep the authoritative document and re-send the
      // mirror rather than edit the wrong node.
      tester.testTextInput.updateEditingValue(_value('abXcd', caret: 3));
      await tester.pump();

      check(controller.latex).equals('ab+cd');
      check(_platformText(tester)).equals('ab+cd');
    });

    testWidgets('math-mode mid-mirror deletion is ignored safely', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      for (final character in 'ab+cd'.split('')) {
        await _softType(tester, character);
      }
      check(controller.latex).equals('ab+cd');

      // The platform deleted the 'c' at index 3, leaving trailing text 'd'.
      // An unmappable math-mode deletion must not become a Backspace at the
      // AST caret (which would delete the trailing 'd' instead).
      tester.testTextInput.updateEditingValue(_value('ab+d', caret: 3));
      await tester.pump();

      check(controller.latex).equals('ab+cd');
      check(_platformText(tester)).equals('ab+cd');
    });

    testWidgets('text-mode mid-mirror deletion deletes the right range', (
      tester,
    ) async {
      final controller = MathEditingController(initialLatex: r'\text{abc}');
      await _pumpSystemField(tester, controller);
      final text = controller.document.root.children.single as TextNode;
      controller.selection = MathSelection.collapsed(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
          offset: 3,
        ),
      );
      await tester.pump();

      // Delete the middle 'b' (body index 1) while 'c' follows it.
      tester.testTextInput.updateEditingValue(_value('ac', caret: 1));
      await tester.pump();

      check(controller.latex).equals(r'\text{ac}');
    });

    testWidgets('end-anchored soft Backspace still deletes one character', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);
      await _softType(tester, 'a');
      await _softType(tester, 'b');
      check(controller.latex).equals('ab');

      tester.testTextInput.updateEditingValue(_value('a', caret: 1));
      await tester.pump();

      check(controller.latex).equals('a');
    });

    testWidgets('math-mode mid-mirror insertion is ignored safely', (
      tester,
    ) async {
      final controller = MathEditingController();
      await _pumpSystemField(tester, controller);

      for (final character in 'ab+cd'.split('')) {
        await _softType(tester, character);
      }
      check(controller.latex).equals('ab+cd');

      // The platform inserted 'X' after 'ab', leaving trailing text '+cd'.
      // An unmappable math-mode insertion must not land at the AST caret.
      tester.testTextInput.updateEditingValue(_value('abX+cd', caret: 3));
      await tester.pump();

      check(controller.latex).equals('ab+cd');
      check(_platformText(tester)).equals('ab+cd');
    });

    testWidgets('text-mode mid-mirror replacement after an escaped space '
        'maps exactly', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\text{hello world}',
      );
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(
        _value(r'\text{hello\ there}', caret: 19),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{hello\ there}');
      // The edit leaves the caret inside the text body, so the platform
      // mirror switches to the scoped plain body.
      check(_platformText(tester)).equals('hello there');
    });

    testWidgets('text-mode mid-mirror insertion after an escaped space maps '
        'exactly', (tester) async {
      final controller = MathEditingController(initialLatex: r'\text{a b}');
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(
        _value(r'\text{a\ Xb}', caret: 11),
      );
      await tester.pump();

      check(controller.latex).equals(r'\text{a\ Xb}');
    });

    testWidgets('text-mode mid-mirror deletion of a whole escaped symbol maps '
        'exactly', (tester) async {
      final controller = MathEditingController(initialLatex: r'\text{a b}');
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(_value(r'\text{ab}', caret: 9));
      await tester.pump();

      check(controller.latex).equals(r'\text{ab}');
    });

    testWidgets('text-mode mid-mirror replacement after an escaped percent '
        'maps exactly', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\text{50\% off}',
      );
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(_value(r'\text{50\% on}'));
      await tester.pump();

      check(controller.latex).equals(r'\text{50\%\ on}');
    });

    testWidgets('a mid-escape platform edit is ignored safely', (tester) async {
      final controller = MathEditingController(initialLatex: r'\text{a b}');
      await _pumpSystemField(tester, controller);

      // Delete only the backslash of the escaped space: the body becomes a
      // literal space, so the offset falls inside an escape and is unmappable.
      tester.testTextInput.updateEditingValue(_value(r'\text{a b}', caret: 10));
      await tester.pump();

      check(controller.latex).equals(r'\text{a\ b}');
      check(_platformText(tester)).equals(r'\text{a\ b}');
    });

    testWidgets('text-mode replacement after an encoder separator maps '
        'exactly', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\text{\newline x}',
      );
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(_value(r'\text{\newline y}'));
      await tester.pump();

      check(controller.latex).equals(r'\text{\newline y}');
    });

    testWidgets('text-mode insertion before a child after an encoder '
        'separator maps exactly', (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\text{\newline x}',
      );
      await _pumpSystemField(tester, controller);

      tester.testTextInput.updateEditingValue(_value(r'\text{\newline Yx}'));
      await tester.pump();

      check(controller.latex).equals(r'\text{\newline Yx}');
    });
  });
}
