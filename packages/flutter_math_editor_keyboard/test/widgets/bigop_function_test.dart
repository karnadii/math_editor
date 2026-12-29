import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        BigOpNode,
        FunctionNode,
        MathDocumentLatexX,
        MathPosition,
        MathSelection,
        SlotSegment,
        mathDocumentFromLatex;

import '../support/keyboard_pages.dart';

Future<void> _pumpField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focusNode = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(controller: controller, focusNode: focusNode),
      ),
    ),
  );
  focusNode.requestFocus();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  bool shift = false,
  String? character,
}) async {
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.pump();
  await tester.pump();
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

void main() {
  group('big operator limits', () {
    test('the four operators decode and round-trip with limits', () {
      const cases = <(String, String, bool)>[
        (r'\sum_{i=1}^n', r'\sum_{i=1}^n', true),
        (r'\int_0^1', r'\int_0^1', true),
        (r'\prod_{k}', r'\prod_k', false),
        (r'\lim_{x\to 0}', r'\lim_{x\to0}', false),
      ];
      for (final (source, canonical, hasUpper) in cases) {
        final document = mathDocumentFromLatex(source);
        final node = document.root.children.single;
        check(node is BigOpNode).isTrue;
        check((node as BigOpNode).lower).isNotNull();
        check(node.upper != null).equals(hasUpper);
        check(document.toLatex()).equals(canonical);
        check(mathDocumentFromLatex(canonical).toLatex()).equals(canonical);
      }
    });

    testWidgets('caret enters and crosses both limit slots', (tester) async {
      final controller = MathEditingController(initialLatex: r'\sum');
      await _pumpField(tester, controller);
      final sum = controller.document.root.children.single as BigOpNode;

      // `^` and `_` after a big operator enter its upper/lower slots.
      await _press(
        tester,
        LogicalKeyboardKey.digit6,
        shift: true,
        character: '^',
      );
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(sum.id, 0)],
          offset: 0,
        ),
      );
      check(controller.latex).equals(r'\sum^{}');

      await _press(tester, LogicalKeyboardKey.digit5);
      check(controller.latex).equals(r'\sum^5');

      // Step out, then open the lower limit.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(
        tester,
        LogicalKeyboardKey.minus,
        shift: true,
        character: '_',
      );
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(sum.id, 0)],
          offset: 0,
        ),
      );
      await _press(tester, LogicalKeyboardKey.keyI);
      check(controller.latex).equals(r'\sum_i^5');

      // Right crosses lower → upper; Left crosses upper → lower.
      await _press(tester, LogicalKeyboardKey.arrowRight);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(sum.id, 1)],
          offset: 0,
        ),
      );
      await _press(tester, LogicalKeyboardKey.keyN);
      check(controller.latex).equals(r'\sum_i^{n5}');

      await _press(tester, LogicalKeyboardKey.arrowLeft);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(sum.id, 0)],
          offset: 1,
        ),
      );
    });

    testWidgets('Tab jumps into an empty lower limit', (tester) async {
      final controller = MathEditingController(initialLatex: r'\sum_{}^{n}');
      await _pumpField(tester, controller);
      final sum = controller.document.root.children.single as BigOpNode;

      controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.tab);

      check(controller.selection.extent).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(sum.id, 0)],
          offset: 0,
        ),
      );
    });

    test('int, prod and lim limits are editable too', () {
      for (final source in <String>[r'\int', r'\prod', r'\lim']) {
        final controller = MathEditingController(initialLatex: source);
        final op = controller.document.root.children.single as BigOpNode;

        controller.typeCharacter('_');
        check(controller.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(op.id, 0)],
            offset: 0,
          ),
        );
        controller.typeCharacter('0');

        controller.moveCursor(TraversalDirection.right);
        controller.typeCharacter('^');
        check(controller.selection.extent).equals(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(op.id, 1)],
            offset: 0,
          ),
        );
        controller.typeCharacter('1');
        check(controller.latex).equals(
          '$source'
          r'_0^1',
        );
      }
    });
  });

  group('function names', () {
    test('the codec decodes function names to FunctionNode', () {
      for (final name in <String>['sin', 'cos', 'log', 'ln']) {
        final node = mathDocumentFromLatex('\\$name').root.children.single;
        check(node is FunctionNode).isTrue;
        check((node as FunctionNode).name).equals(name);
      }
      final limit = mathDocumentFromLatex(r'\lim').root.children.single;
      check(limit is BigOpNode).isTrue;
    });

    testWidgets('Functions tab keys insert FunctionNode atoms', (tester) async {
      final controller = MathEditingController();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathKeyboard(controller: controller)),
        ),
      );
      for (final label in <String>[
        'Sine',
        'Cosine',
        'Logarithm',
        'Natural logarithm',
      ]) {
        await showPage(tester, 'fx', settles: false);
        await tester.pump();
        await tester.tap(_key(label));
        await tester.pump();
      }

      final nodes = controller.document.root.children;
      check(nodes.length).equals(4);
      for (final node in nodes) {
        check(node is FunctionNode).isTrue;
      }
      check(controller.latex).equals(r'\sin\cos\log\ln');
    });
  });
}
