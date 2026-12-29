import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/editor_internals.dart' show SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

// These tests pin the pure rules at the widget boundary by applying the same
// `SmartInput` functions the production input layer uses. Real key-event
// coverage for the wired pipeline lives in
// `test/input/smart_input_keys_test.dart`.

Widget _field(MathEditingController controller) => MaterialApp(
  home: Scaffold(body: MathField(controller: controller)),
);

void _apply(
  MathEditingController controller,
  EditorState Function(EditorState) rule,
) => controller.value = rule(controller.value);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

void main() {
  testWidgets('`/` wraps the preceding term, caret in the denominator', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'ab');
    await tester.pumpWidget(_field(controller));

    _apply(controller, SmartInput.wrapTermInFraction);
    await tester.pump();

    check(controller.latex).equals(r'\frac{ab}{}');
    check(controller.selection.extent.slotPath.length).equals(1);
    check(_box(tester).hitMap.hitBoxes.isNotEmpty).isTrue;

    controller.insertSymbol('2');
    await tester.pump();
    check(controller.latex).equals(r'\frac{ab}{2}');
  });

  testWidgets('`^` creates a superscript on the preceding atom', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    await tester.pumpWidget(_field(controller));

    _apply(
      controller,
      (state) => SmartInput.applyScript(state, superscript: true),
    );
    await tester.pump();
    controller.insertSymbol('2');
    await tester.pump();

    check(controller.latex).equals('x^2');
    expect(find.byType(RenderMathEditable), findsOneWidget);
  });

  testWidgets('`_` creates a subscript on the preceding atom', (tester) async {
    final controller = MathEditingController(initialLatex: 'x');
    await tester.pumpWidget(_field(controller));

    _apply(
      controller,
      (state) => SmartInput.applyScript(state, superscript: false),
    );
    await tester.pump();
    controller.insertSymbol('1');
    await tester.pump();

    check(controller.latex).equals('x_1');
    expect(find.byType(RenderMathEditable), findsOneWidget);
  });

  testWidgets('script rule enters a big operator limit', (tester) async {
    final controller = MathEditingController(initialLatex: r'\sum');
    await tester.pumpWidget(_field(controller));

    _apply(
      controller,
      (state) => SmartInput.applyScript(state, superscript: true),
    );
    await tester.pump();
    controller.insertSymbol('i');
    await tester.pump();

    check(controller.latex).equals(r'\sum^i');
  });

  testWidgets('opening fences insert a pair with the caret inside', (
    tester,
  ) async {
    const pairs = [
      ('(', r'\left(\right)'),
      ('[', r'\left[\right]'),
      ('{', r'\left\{\right\}'),
      ('|', r'\left|\right|'),
    ];
    for (final (typed, expected) in pairs) {
      final controller = MathEditingController();
      await tester.pumpWidget(_field(controller));
      _apply(controller, (state) => SmartInput.applyCharacter(state, typed));
      await tester.pump();
      check(controller.latex).equals(expected);
      check(controller.selection.extent.slotPath.length).equals(1);
    }
  });

  testWidgets('a matching closer at the body end steps out', (tester) async {
    final controller = MathEditingController();
    await tester.pumpWidget(_field(controller));
    _apply(controller, (state) => SmartInput.applyCharacter(state, '('));
    await tester.pump();
    controller.insertSymbol('x');
    await tester.pump();
    check(controller.latex).equals(r'\left(x\right)');

    _apply(controller, (state) => SmartInput.applyCharacter(state, ')'));
    await tester.pump();
    controller.insertSymbol('+');
    controller.insertSymbol('1');
    await tester.pump();

    check(controller.latex).equals(r'\left(x\right)+1');
    expect(find.byType(RenderMathEditable), findsOneWidget);
  });

  testWidgets('Backspace at a slot start steps out, then deletes one atom', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(_field(controller));
    final fraction = controller.document.root.children.single as FractionNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: [SlotSegment(fraction.id, 1)], offset: 0),
    );
    await tester.pump();

    _apply(controller, SmartInput.backspace);
    await tester.pump();
    check(controller.selection.isCollapsed).isTrue;
    check(controller.latex).equals(r'\frac{a}{b}');
    check(controller.selection.extent.slotPath.single.slotIndex).equals(0);

    _apply(controller, SmartInput.backspace);
    await tester.pump();
    check(controller.latex).equals(r'\frac{}{b}');
    expect(find.byType(RenderMathEditable), findsOneWidget);
  });

  testWidgets('Tab moves the caret into the next empty placeholder', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{}');
    await tester.pumpWidget(_field(controller));
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();

    _apply(controller, SmartInput.tab);
    await tester.pump();
    final fraction = controller.document.root.children.single as FractionNode;
    check(
      controller.selection.extent,
    ).equals(MathPosition(slotPath: [SlotSegment(fraction.id, 1)], offset: 0));

    controller.insertSymbol('2');
    await tester.pump();
    check(controller.latex).equals(r'\frac{a}{2}');
  });

  testWidgets('Tab with no placeholder left requests a focus change', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x');
    await tester.pumpWidget(_field(controller));

    final result = SmartInput.tabWithFocus(controller.value);
    check(result.moveFocusToNextField).isTrue;
    check(result.state).equals(controller.value);
    expect(find.byType(RenderMathEditable), findsOneWidget);
  });
}
