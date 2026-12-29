import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show TextInputAction, TextEditingValue, TextRange, TextSelection;
import 'package:flutter/widgets.dart' show FocusNode, ValueChanged;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        MathDocument,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        SymbolNode,
        TextNode;

const _rawSource = r'\mathbb{R}';

Future<FocusNode> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  ValueChanged<String>? onSubmit,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: MathField(
          controller: controller,
          focusNode: focus,
          onSubmitted: onSubmit,
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  return focus;
}

Future<void> _doubleTapRaw(WidgetTester tester) async {
  final box = tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
  final raw = box.hitMap.document.root.children.whereType<RawLatexNode>().first;
  final hits = box.hitMap.hitBoxes.where(
    (candidate) => candidate.ref.nodeId == raw.id,
  );
  final point = hits.isEmpty
      ? box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2))
      : box.localToGlobal(hits.first.rect.center);
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

TextNode _sourceNode(MathEditingController controller) =>
    controller.document.root.children.whereType<TextNode>().first;

String _source(MathEditingController controller) =>
    _sourceNode(controller).body.children
        .map((node) => (node as SymbolNode).value)
        .join();

String _platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

Future<void> _update(
  WidgetTester tester,
  String text, {
  TextRange composing = TextRange.empty,
  TextSelection? selection,
}) async {
  tester.testTextInput.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: selection ?? TextSelection.collapsed(offset: text.length),
      composing: composing,
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets('raw entry exposes a source-only mirror and full selection', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    final rawId = (controller.document.root.children.single as RawLatexNode).id;
    await _pumpField(tester, controller);

    await _doubleTapRaw(tester);

    check(_sourceNode(controller).id).equals(rawId);
    check(_source(controller)).equals(_rawSource);
    check(_platformText(tester)).equals(_rawSource);
    final selection = tester.testTextInput.editingState! as Map;
    check(selection['selectionBase']).equals(0);
    check(selection['selectionExtent']).equals(_rawSource.length);
    check(tester.testTextInput.isVisible).isTrue;
    final inputType = tester.testTextInput.setClientArgs!['inputType'] as Map;
    check(inputType['name']).equals('TextInputType.text');
  });

  testWidgets('composition previews leave source unchanged and commit once', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    await _pumpField(tester, controller);
    await _doubleTapRaw(tester);

    await _update(tester, 'e', composing: const TextRange(start: 0, end: 1));
    check(_source(controller)).equals(_rawSource);
    await _update(tester, 'é', composing: const TextRange(start: 0, end: 1));
    check(_source(controller)).equals(_rawSource);

    await _update(tester, 'é');
    check(_source(controller)).equals('é');
    check(_platformText(tester)).equals('é');
  });

  testWidgets('a mid-source IME replacement preserves surrounding siblings', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_rawSource+x');
    await _pumpField(tester, controller);
    await _doubleTapRaw(tester);
    final siblingIds = controller.document.root.children
        .skip(1)
        .map((node) => node.id)
        .toList();

    await _update(tester, r'\mathbb{S}');

    check(_source(controller)).equals(r'\mathbb{S}');
    // The raw node has two structured siblings, `+` and `x`;
    // both must stay untouched, rather than assuming a single trailing sibling.
    check(controller.document.root.children.length)
        .equals(siblingIds.length + 1);
    check(controller.document.root.children.skip(1).map((node) => node.id))
        .deepEquals(siblingIds);
    check(controller.latex).equals(r'\text{\textbackslash{}mathbb\{S\}}+x');
  });

  testWidgets('selection-only platform updates move the source caret', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _rawSource);
    await _pumpField(tester, controller);
    await _doubleTapRaw(tester);

    await _update(
      tester,
      _rawSource,
      selection: const TextSelection.collapsed(offset: 3),
    );

    check(_source(controller)).equals(_rawSource);
    check(controller.selection.isCollapsed).isTrue;
    check(controller.selection.extent.offset).equals(3);
  });

  testWidgets('selection-only update cannot split a source grapheme', (
    tester,
  ) async {
    const source = 'e\u0301+👩‍💻';
    final controller = MathEditingController();
    controller.value = EditorState(
      document: MathDocument(
        root: MathSlot([RawLatexNode(id: 'raw', latex: source)]),
      ),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await _pumpField(tester, controller);
    await _doubleTapRaw(tester);
    await _update(
      tester,
      source,
      selection: const TextSelection.collapsed(offset: 2),
    );
    final caret = controller.selection;

    await _update(
      tester,
      source,
      selection: const TextSelection.collapsed(offset: 1),
    );

    check(_source(controller)).equals(source);
    check(controller.selection).equals(caret);
    check(controller.selection.extent.offset).equals(1);
    check(_platformText(tester)).equals(source);
  });

  testWidgets('UTF-16 replacement respects emoji and combining graphemes', (
    tester,
  ) async {
    const source = 'e\u0301+👩‍💻';
    final controller = MathEditingController();
    controller.value = EditorState(
      document: MathDocument(
        root: MathSlot([RawLatexNode(id: 'raw', latex: source)]),
      ),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await _pumpField(tester, controller);
    await _doubleTapRaw(tester);

    await _update(tester, 'e\u0301-👩‍💻');

    check(_source(controller)).equals('e\u0301-👩‍💻');
    check(_sourceNode(controller).body.length).equals(3);
    check(controller.selection.extent.offset).equals(3);
  });

  testWidgets('Done commits source without firing onSubmitted', (tester) async {
    var submissions = 0;
    final controller = MathEditingController(initialLatex: _rawSource);
    await _pumpField(
      tester,
      controller,
      onSubmit: (_) {
        submissions++;
      },
    );
    await _doubleTapRaw(tester);
    await _update(tester, r'\frac{a}{b}');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.pump();

    check(submissions).equals(0);
    check(controller.latex).equals(r'\frac{a}{b}');
    check(_platformText(tester)).equals(r'\frac{a}{b}');
    check(controller.document.root.children.single is TextNode).isFalse;
  });
}
