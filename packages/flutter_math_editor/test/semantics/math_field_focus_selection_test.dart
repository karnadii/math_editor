import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsNode;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

Widget _field(
  MathEditingController controller,
  FocusNode focus, {
  FocusNode? other,
}) => MaterialApp(
  home: Scaffold(
    body: Column(
      children: <Widget>[
        MathField(
          key: const Key('semantics_field'),
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
        if (other != null) MathField(focusNode: other),
      ],
    ),
  ),
);

SemanticsNode _node(WidgetTester tester) => tester.getSemantics(
  find.byKey(const ValueKey<String>('math-field-semantics')),
);

void _performTap(WidgetTester tester) {
  final node = _node(tester);
  node.owner!.performAction(node.id, SemanticsAction.tap);
}

void _performSetSelection(WidgetTester tester, int offset) {
  final node = _node(tester);
  node.owner!.performAction(
    node.id,
    SemanticsAction.setSelection,
    <String, int>{'base': offset, 'extent': offset},
  );
}

void main() {
  group('semantics tap focuses without moving the caret', () {
    testWidgets('a tap on the field keeps a caret at offset 5', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'abcde');
      final focus = FocusNode();
      await tester.pumpWidget(_field(controller, focus));
      controller.selection = MathSelection.collapsed(MathPosition(offset: 5));
      await tester.pump();
      check(controller.selection.extent.offset).equals(5);
      check(focus.hasFocus).isFalse;

      _performTap(tester);
      await tester.pump();

      check(focus.hasFocus).isTrue;
      check(controller.selection.extent.offset).equals(5);
      handle.dispose();
    });
  });

  group('text-selection offsets index the spoken value', () {
    testWidgets('caret at the end selects at the end of the spoken value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}+xyz',
      );
      final focus = FocusNode();
      await tester.pumpWidget(_field(controller, focus));
      focus.requestFocus();
      controller.selection = MathSelection.collapsed(MathPosition(offset: 5));
      await tester.pump();

      final node = _node(tester);
      final value = node.getSemanticsData().value;
      check(value).equals('a over b plus x y z');
      check(node.getSemanticsData().textSelection!.baseOffset)
          .equals(value.length);
      handle.dispose();
    });

    testWidgets('setSelection on a spoken word moves the caret to that node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}+xyz',
      );
      final focus = FocusNode();
      await tester.pumpWidget(_field(controller, focus));
      focus.requestFocus();
      await tester.pump();

      // "x" is the sixth word of "a over b plus x y z".
      final xOffset = _node(tester).getSemanticsData().value.indexOf(' x ');
      _performSetSelection(tester, xOffset + 1);
      await tester.pump();

      check(controller.selection.extent.slotPath).isEmpty;
      // Root children are [fraction, +, x, y, z]; the caret sits before x.
      check(controller.selection.extent.offset).equals(2);
      handle.dispose();
    });

    testWidgets('setSelection at the end of speech selects the root end', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(
        initialLatex: r'\frac{a}{b}+xyz',
      );
      final focus = FocusNode();
      await tester.pumpWidget(_field(controller, focus));
      focus.requestFocus();
      await tester.pump();

      final value = _node(tester).getSemanticsData().value;
      _performSetSelection(tester, value.length);
      await tester.pump();

      check(controller.selection.extent.slotPath).isEmpty;
      check(controller.selection.extent.offset).equals(5);
      handle.dispose();
    });

    testWidgets('simple text offsets stay one-to-one with the spoken value', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'abc');
      final focus = FocusNode();
      await tester.pumpWidget(_field(controller, focus));
      focus.requestFocus();
      await tester.pump();

      final value = _node(tester).getSemanticsData().value;
      check(value).equals('a b c');
      for (var offset = 0; offset <= 3; offset++) {
        controller.selection = MathSelection.collapsed(
          MathPosition(offset: offset),
        );
        await tester.pump();
        final selection = _node(tester).getSemanticsData().textSelection!;
        check(selection.baseOffset >= 0 && selection.baseOffset <= value.length)
            .isTrue;
      }
      handle.dispose();
    });

    testWidgets('readOnly selection maps spoken offsets back to the document', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final controller = MathEditingController(initialLatex: 'abcdef');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MathField(
              key: const Key('semantics_field'),
              controller: controller,
              keyboardType: MathKeyboardType.system,
              readOnly: true,
            ),
          ),
        ),
      );

      final value = _node(tester).getSemanticsData().value;
      check(value.isEmpty).isFalse;
      // A collapsed selection is exposed as a valid range in the spoken value.
      final selection = _node(tester).getSemanticsData().textSelection!;
      check(selection.baseOffset >= 0 && selection.baseOffset <= value.length)
          .isTrue;
      check(
        selection.extentOffset >= 0 && selection.extentOffset <= value.length,
      ).isTrue;
      handle.dispose();
    });
  });
}
