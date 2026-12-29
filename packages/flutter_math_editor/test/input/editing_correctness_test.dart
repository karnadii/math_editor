import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, RawLatexNode, SlotSegment, TextNode;

Future<FocusNode> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focus),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return focus;
}

Future<void> _type(WidgetTester tester, String text) async {
  for (final code in text.codeUnits) {
    await tester.sendKeyEvent(
      LogicalKeyboardKey.keyA,
      character: String.fromCharCode(code),
    );
    await tester.pump();
  }
}

void main() {
  testWidgets(r'an unknown \hat command commits raw LaTeX', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, r'\hat');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    check(controller.latex).equals(r'\hat');
    check(controller.document.root.children.single).isA<RawLatexNode>();
  });

  testWidgets('a balanced parenthesis group is one / term', (tester) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, 'a+(b)/');

    check(controller.latex).equals(r'a+\frac{\left(b\right)}{}');
  });

  testWidgets('Right collapses a selection to its end', (tester) async {
    final controller = MathEditingController(initialLatex: 'abc');
    await _pumpField(tester, controller);
    controller.selection = MathSelection(
      base: MathPosition(offset: 1),
      extent: MathPosition(offset: 3),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();

    check(controller.selection.isCollapsed).isTrue;
    check(controller.selection.extent.offset).equals(3);
  });

  testWidgets('a long sequence of spaced keys forms many undo steps', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    for (var i = 0; i < 8; i++) {
      await _type(tester, 'x');
      await tester.pump(const Duration(milliseconds: 400));
    }

    check(controller.canUndo).isTrue;
    // Anchoring the window to the first push means the run cannot grow into
    // a single 3-second undo step.
    check(controller.document.root.children.length).equals(8);
  });

  testWidgets('hardware Space types a space inside \\text', (tester) async {
    final controller = MathEditingController(initialLatex: r'\text{ab}');
    await _pumpField(tester, controller);
    final text = controller.document.root.children.single as TextNode;
    controller.selection = MathSelection.collapsed(
      MathPosition(slotPath: <SlotSegment>[SlotSegment(text.id, 0)], offset: 2),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    check(controller.latex.contains(r'ab\ ')).isTrue;
  });

  testWidgets('hardware Space in math mode is not a document symbol', (
    tester,
  ) async {
    final controller = MathEditingController();
    await _pumpField(tester, controller);

    await _type(tester, 'ab');
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();

    check(controller.latex).equals('ab');
    check(controller.document.root.children.length).equals(2);
  });
}
