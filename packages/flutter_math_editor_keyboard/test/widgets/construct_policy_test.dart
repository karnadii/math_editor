/// Host construct policy through a live field and hosted keyboard.
///
/// Every rejected construct below is driven through real user input: hardware
/// keys, the platform clipboard and virtual-keyboard taps. Programmatic
/// `controller.latex = …` loading stays lossless.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart'
    show FocusNode, KeyedSubtree, Offset, Semantics, SizedBox, ValueKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show ControllerHostBinding, RenderMathEditable, RenderMathEditableBox;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Align, Alignment, MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        ChemistryNode,
        CommandBufferNode,
        MathConstructPolicy,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        MatrixNode,
        RawLatexNode,
        TextNode,
        mathDocumentFromLatex;

import '../support/keyboard_pages.dart';

Future<MathEditingController> _pumpField(
  WidgetTester tester, {
  String? initialLatex,
  MathConstructPolicy constructPolicy = MathConstructPolicy.calculator,
  MathConstructPolicy? fieldPolicy,
  MathClipboard? clipboard,
}) async {
  final controller = MathEditingController(
    initialLatex: initialLatex,
    constructPolicy: constructPolicy,
  );
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 600,
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.custom,
                constructPolicy: fieldPolicy,
                clipboard: clipboard,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  // Let the view-insets host slide the hosted keyboard in.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
  return controller;
}

/// The finder key sits on a `KeyedSubtree`; the label lives on the engine's
/// single semantics node beneath it.
Finder _vkey(String label) => find.descendant(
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

Future<void> _openTab(WidgetTester tester, String id) async {
  await showPage(tester, id, settles: false);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  bool shift = false,
  String? character,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyEvent(key, character: character);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump();
}

Future<void> _paste(WidgetTester tester) async {
  await _press(
    tester,
    LogicalKeyboardKey.keyV,
    modifier: LogicalKeyboardKey.controlLeft,
  );
  await tester.pump();
  await tester.pump();
}

List<MathNode> _nodes(MathEditingController controller) {
  final result = <MathNode>[];
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      result.add(node);
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(controller.document.root);
  return result;
}

Offset _nodePoint(WidgetTester tester, String nodeId) {
  final box = tester.renderObject<RenderMathEditableBox>(
    find.descendant(
      of: find.byType(MathField),
      matching: find.byType(RenderMathEditable),
    ),
  );
  final hits = box.hitMap.hitBoxes.where(
    (hit) => hit.ref.nodeId == nodeId && !hit.ref.isRoot,
  );
  if (hits.isEmpty) {
    return box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2));
  }
  return box.localToGlobal(hits.first.rect.center);
}

Future<void> _doubleTapNode(WidgetTester tester, String nodeId) async {
  final point = _nodePoint(tester, nodeId);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('calculator blocks a pasted chemistry construct', (tester) async {
    final clipboard = InMemoryMathClipboard(initialText: r'\ce{H2O}');
    final controller = await _pumpField(
      tester,
      initialLatex: 'x',
      clipboard: clipboard,
    );

    await _paste(tester);

    check(controller.latex).equals('x');
    check(_nodes(controller).whereType<ChemistryNode>()).isEmpty;
  });

  testWidgets('calculator blocks an unsupported chemistry raw fallback', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard(initialText: r'\ce{H2O(solid)}');
    final controller = await _pumpField(
      tester,
      initialLatex: 'x',
      clipboard: clipboard,
    );

    await _paste(tester);

    check(controller.latex).equals('x');
    check(_nodes(controller).whereType<RawLatexNode>()).isEmpty;
  });

  testWidgets('calculator blocks commented unsupported chemistry', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard(
      initialText: '\\ce %ignored\n {H2O(solid)}',
    );
    final controller = await _pumpField(
      tester,
      initialLatex: 'x',
      clipboard: clipboard,
    );

    await _paste(tester);

    check(controller.latex).equals('x');
    check(_nodes(controller).whereType<RawLatexNode>()).isEmpty;
  });

  testWidgets('calculator blocks an unsupported text raw fallback', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard(initialText: r'\textup{a $b$}');
    final controller = await _pumpField(
      tester,
      initialLatex: 'x',
      clipboard: clipboard,
    );

    await _paste(tester);

    check(controller.latex).equals('x');
    check(_nodes(controller).whereType<RawLatexNode>()).isEmpty;
  });

  testWidgets('calculator still accepts ordinary pasted math', (tester) async {
    final clipboard = InMemoryMathClipboard(initialText: 'x^2');
    final controller = await _pumpField(tester, clipboard: clipboard);

    await _paste(tester);

    check(controller.latex).equals('x^2');
  });

  testWidgets('a loaded chemistry document stays lossless but cannot be '
      'source-edited by double-tap', (tester) async {
    final controller = await _pumpField(tester, initialLatex: r'\ce{H2O}');
    final chemistry = controller.document.root.children.single;
    check(chemistry).isA<ChemistryNode>();

    await _doubleTapNode(tester, chemistry.id);

    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(_nodes(controller).whereType<TextNode>()).isEmpty;
    check(controller.document.root.children.single).isA<ChemistryNode>();
    check(controller.selection).equals(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
  });

  testWidgets('programmatic latex loading ignores the policy', (tester) async {
    final controller = await _pumpField(tester);

    controller.latex = r'\ce{H2O}';
    await tester.pump();

    check(controller.latex).equals(r'\ce{H2O}');
    check(controller.document.root.children.single).isA<ChemistryNode>();
    check(tester.takeException()).isNull;
  });

  testWidgets('calculator hides the key to the text keyboard', (tester) async {
    final controller = await _pumpField(tester);
    await _openTab(tester, 'abc');

    expect(_vkey('Text keyboard'), findsNothing);
    check(_nodes(controller).whereType<TextNode>()).isEmpty;
  });

  testWidgets('calculator blocks pmatrix but keeps cases piecewise', (
    tester,
  ) async {
    final controller = await _pumpField(tester);
    await _openTab(tester, 'fx');

    await tester.tap(_vkey('Parenthesized matrix'));
    await tester.pump();
    check(controller.latex).equals('');
    check(_nodes(controller).whereType<MatrixNode>()).isEmpty;

    await _openTab(tester, 'fx');
    await tester.tap(_vkey('Cases, long-press for Aligned'));
    await tester.pump();
    check(controller.latex).startsWith(r'\begin{cases}');
    check(controller.document.root.children.single).isA<MatrixNode>();
    check((controller.document.root.children.single as MatrixNode).environment)
        .equals('cases');
  });

  testWidgets('calculator blocks aligned matrices from every controller path', (
    tester,
  ) async {
    final controller = await _pumpField(tester);

    controller.insertMatrix('aligned');
    await tester.pump();
    check(controller.latex).equals('');

    controller.insertStructure(
      mathDocumentFromLatex(
        r'\begin{aligned}a&=b\end{aligned}',
        ids: controller.ids,
      ).root.children.single,
    );
    await tester.pump();
    check(controller.latex).equals('');
    check(_nodes(controller).whereType<MatrixNode>()).isEmpty;
  });

  testWidgets('calculator allows normal hardware typing', (tester) async {
    final controller = await _pumpField(tester);

    await _press(tester, LogicalKeyboardKey.keyX);
    await _press(tester, LogicalKeyboardKey.equal, shift: true, character: '+');
    await _press(tester, LogicalKeyboardKey.digit1);

    check(controller.latex).equals('x+1');
  });

  testWidgets('an explicit MathField policy overrides its controller', (
    tester,
  ) async {
    final controller = await _pumpField(
      tester,
      constructPolicy: MathConstructPolicy.all,
      fieldPolicy: MathConstructPolicy.calculator,
    );
    check(controller.constructPolicy).equals(MathConstructPolicy.calculator);

    await _openTab(tester, 'fx');
    await tester.tap(_vkey('Parenthesized matrix'));
    await tester.pump();

    check(controller.latex).equals('');
  });

  testWidgets('allowCommandMode false keeps a backslash literal', (
    tester,
  ) async {
    final controller = await _pumpField(
      tester,
      constructPolicy: MathConstructPolicy.calculator.copyWith(
        allowCommandMode: false,
      ),
    );

    await _press(tester, LogicalKeyboardKey.backslash, character: r'\');
    await _press(tester, LogicalKeyboardKey.keyT);
    await _press(tester, LogicalKeyboardKey.keyE);
    await _press(tester, LogicalKeyboardKey.keyX);
    await _press(tester, LogicalKeyboardKey.keyT);
    await _press(
      tester,
      LogicalKeyboardKey.bracketLeft,
      shift: true,
      character: '{',
    );

    check(_nodes(controller).whereType<CommandBufferNode>()).isEmpty;
    check(_nodes(controller).whereType<TextNode>()).isEmpty;
    check(controller.document.root.isEmpty).isFalse;
  });
}
