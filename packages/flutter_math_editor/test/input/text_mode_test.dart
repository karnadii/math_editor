import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show effectiveKeyboardType, stepOutOfText;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FunctionNode, MathPosition, MathSelection, SlotSegment, TextNode;

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  MathKeyboardType keyboardType = MathKeyboardType.none,
}) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: keyboardType,
        ),
      ),
    ),
  );
  focusNode.requestFocus();
  await tester.pump();
}

/// A caret position inside the first text node's body.
MathPosition _caretInsideFirstText(
  MathEditingController controller, {
  int offset = 1,
}) {
  final text = controller.document.root.children.whereType<TextNode>().single;
  return MathPosition(
    slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
    offset: offset,
  );
}

void main() {
  group('effectiveKeyboardType', () {
    test('a caret inside a text node keeps the requested keyboard type', () {
      // Text mode no longer forces the OS keyboard. The
      // hosted math keyboard stays in custom mode (and an explicit system
      // request still raises the device keyboard).
      for (final requested in MathKeyboardType.values) {
        final controller = MathEditingController();
        controller.insertTextNode();
        check(controller.isInTextMode).isTrue;
        check(
          effectiveKeyboardType(controller, requested),
          because: '$requested',
        ).equals(requested.resolve());
      }
    });

    test('leaving text mode restores the requested type', () {
      final controller = MathEditingController(initialLatex: r'\text{hi}');
      check(controller.isInTextMode).isFalse;
      for (final requested in MathKeyboardType.values) {
        check(effectiveKeyboardType(controller, requested))
            .equals(requested.resolve());
      }

      controller.selection = MathSelection.collapsed(
        _caretInsideFirstText(controller),
      );
      check(effectiveKeyboardType(controller, MathKeyboardType.custom))
          .equals(MathKeyboardType.custom);

      controller.selection = MathSelection.collapsed(
        _caretInsideFirstText(controller, offset: 2),
      );
      final stepped = stepOutOfText(controller.value);
      check(stepped).isNotNull();
      controller.applyEdit(stepped!);
      check(controller.isInTextMode).isFalse;
      check(effectiveKeyboardType(controller, MathKeyboardType.none))
          .equals(MathKeyboardType.none);
    });
  });

  testWidgets('a hosted custom field never raises the OS keyboard in text '
      'mode', (tester) async {
    // The app keyboard is the only keyboard in custom mode,
    // including while the caret is in a `\text{}` body. The platform
    // connection stays `TextInputType.none` and is never shown.
    final controller = MathEditingController(initialLatex: r'\text{hi}+1');
    await _pumpField(tester, controller);

    String? inputTypeName() {
      final type =
          tester.testTextInput.setClientArgs?['inputType']
              as Map<String, dynamic>?;
      return type?['name'] as String?;
    }

    check(tester.testTextInput.hasAnyClients).isTrue;
    check(inputTypeName()).equals('TextInputType.none');
    check(tester.testTextInput.isVisible).isFalse;

    controller.selection = MathSelection.collapsed(
      _caretInsideFirstText(controller),
    );
    await tester.pump();
    check(inputTypeName()).equals('TextInputType.none');
    check(tester.testTextInput.isVisible).isFalse;

    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    check(inputTypeName()).equals('TextInputType.none');
    check(tester.testTextInput.isVisible).isFalse;
  });

  group('text node entry and exit', () {
    test('insertTextNode places the caret inside an empty text node', () {
      final controller = MathEditingController();
      controller.insertTextNode();

      check(controller.latex).equals(r'\text{}');
      check(controller.isInTextMode).isTrue;
      final node = controller.document.root.children.single;
      check(node is TextNode).isTrue;
      check((node as TextNode).body.isEmpty).isTrue;
    });

    test('repeated Backspace deletes an empty text node and then the '
        'preceding atom', () {
      final controller = MathEditingController();
      controller.typeCharacter('y');
      controller.insertTextNode();
      check(controller.latex).equals(r'y\text{}');
      check(controller.isInTextMode).isTrue;

      controller.smartBackspace();
      check(controller.latex).equals('y');
      check(controller.selection.extent).equals(MathPosition(offset: 1));
      controller.smartBackspace();
      check(controller.latex).isEmpty;
      check(controller.isInTextMode).isFalse;
    });

    test('typing inside a text node and `}` steps out', () {
      final controller = MathEditingController();
      controller.insertTextNode();

      controller.typeTextAware('a');
      controller.typeTextAware('b');
      check(controller.latex).equals(r'\text{ab}');
      check(controller.isInTextMode).isTrue;

      controller.typeTextAware('}');
      check(controller.isInTextMode).isFalse;
      check(controller.latex).equals(r'\text{ab}');

      controller.typeTextAware('c');
      check(controller.latex).equals(r'\text{ab}c');
    });

    test('typing a literal `\\text{` opens a node with the caret inside', () {
      final controller = MathEditingController();
      for (final character in r'\text{'.split('')) {
        controller.typeTextAware(character);
      }

      check(controller.latex).equals(r'\text{}');
      check(controller.isInTextMode).isTrue;
      final node = controller.document.root.children.single;
      check(node is TextNode).isTrue;
    });

    test('typing `}` mid-body keeps it as a literal character', () {
      final controller = MathEditingController();
      controller.insertTextNode();
      controller.typeTextAware('a');
      controller.typeTextAware('}');
      controller.typeTextAware('b');
      check(controller.latex).equals(r'\text{a}b');
    });
  });

  test('insertFunction inserts a FunctionNode atom', () {
    final controller = MathEditingController();
    controller.insertFunction('sin');

    final node = controller.document.root.children.single;
    check(node is FunctionNode).isTrue;
    check((node as FunctionNode).name).equals('sin');
    check(controller.latex).equals(r'\sin');
  });
}
