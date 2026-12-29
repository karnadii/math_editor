/// User-level chemistry field coverage: gestures, source IME, history,
/// clipboard, read-only selection, wrapping and accessibility scale.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart'
    show
        LogicalKeyboardKey,
        TextEditingValue,
        TextInputAction,
        TextRange,
        TextSelection;
import 'package:flutter/widgets.dart'
    show
        Align,
        Alignment,
        EdgeInsets,
        FocusNode,
        MediaQuery,
        MediaQueryData,
        Offset,
        SizedBox,
        StringCharacters,
        TextScaler;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/input/raw_latex_editing.dart'
    show RawLatexEditSession;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show InputDecoration, MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        ChemistryNode,
        EditorState,
        FractionNode,
        LatexCodec,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        SlotSegment,
        SymbolNode,
        TextNode;

const _reaction = r'\ce{2H2 + O2 -> 2H2O}';
const _editedReaction = r'\ce{3H2 + O2 -> 2H2O}';
const _groups = r'\ce{(H2O)(O2)}';

Future<FocusNode> _pumpField(
  WidgetTester tester,
  MathEditingController controller, {
  bool readOnly = false,
  bool softWrap = false,
  double width = 520,
  double? height,
  double textScale = 1,
  MathClipboard? clipboard,
}) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: height,
              child: MathField(
                controller: controller,
                focusNode: focus,
                clipboard: clipboard,
                readOnly: readOnly,
                softWrap: softWrap,
                keyboardType: MathKeyboardType.system,
                style: const MathFieldStyle(fontSize: 20),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.all(4),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.pump();
  return focus;
}

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

Offset _nodePoint(WidgetTester tester, String nodeId, {bool last = false}) {
  final box = _box(tester);
  final hits = box.hitMap.hitBoxes.where(
    (hit) => hit.ref.nodeId == nodeId && !hit.ref.isRoot,
  );
  if (hits.isEmpty) {
    return box.localToGlobal(Offset(box.size.width / 2, box.size.height / 2));
  }
  final hit = last ? hits.last : hits.first;
  return box.localToGlobal(hit.rect.center);
}

Future<void> _doubleTapAt(WidgetTester tester, Offset point) async {
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

Future<void> _doubleTapNode(WidgetTester tester, String nodeId) =>
    _doubleTapAt(tester, _nodePoint(tester, nodeId));

Future<void> _mouseDrag(WidgetTester tester, Offset start, Offset end) async {
  final gesture = await tester.startGesture(
    start,
    kind: PointerDeviceKind.mouse,
  );
  final delta = end - start;
  for (var step = 1; step <= 8; step++) {
    await gesture.moveTo(start + delta * (step / 8));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

String _platformText(WidgetTester tester) =>
    tester.testTextInput.editingState!['text']! as String;

Future<void> _updatePlatform(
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

Future<void> _done(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pump();
  await tester.pump();
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
  String? character,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key, character: character);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await tester.pump();
  await tester.pump();
}

List<MathNode> _allNodes(MathEditingController controller) {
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

TextNode _sourceNode(MathEditingController controller, String id) =>
    _allNodes(controller)
        .whereType<TextNode>()
        .firstWhere((node) => node.id == id);

String _sourceOf(MathEditingController controller, String id) => _sourceNode(
  controller,
  id,
).body.children.map((node) => (node as SymbolNode).value).join();

MathSelection _selection(int index) => MathSelection(
  base: MathPosition(offset: index),
  extent: MathPosition(offset: index + 1),
);

EditorState _doubleTapBaseline(MathEditingController controller) =>
    EditorState(document: controller.document, selection: _selection(0));

void main() {
  test('source transaction starts by chemistry id and cancels exactly', () {
    final controller = MathEditingController(initialLatex: _reaction);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    final baseline = _doubleTapBaseline(controller);
    final session = RawLatexEditSession.start(
      state: baseline,
      nodeId: chemistry.id,
      ids: controller.ids,
    );

    check(session).isNotNull;
    check(session!.source).equals(_reaction);
    check(session.transientState.document.root.children.single).isA<TextNode>();
    check(session.cancel()).equals(baseline);
  });

  test('MathNodeFactory.chemistry uses fresh controller-owned ids', () {
    final controller = MathEditingController(initialLatex: 'x');
    final existing = _allNodes(controller).map((node) => node.id).toSet();
    final first = controller.nodes.chemistry(r'\ce{H2O}');
    final second = controller.nodes.chemistry(r'\ce{O2}');

    check(first).isA<ChemistryNode>();
    check(first.latex).equals(r'\ce{H2O}');
    check(second.latex).equals(r'\ce{O2}');
    check(existing.contains(first.id)).isFalse;
    check(existing.contains(second.id)).isFalse;
    check(<String>{first.id, second.id}.length).equals(2);
  });

  testWidgets('a reaction decodes and renders as one chemistry atom', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _reaction);
    await _pumpField(tester, controller);
    final chemistry = controller.document.root.children.single;

    check(chemistry).isA<ChemistryNode>();
    check((chemistry as ChemistryNode).latex).equals(_reaction);
    check(controller.latex).equals(_reaction);
    check(
      _box(tester).hitMap.hitBoxes
          .where((hit) => hit.ref.nodeId == chemistry.id && !hit.ref.isRoot),
    ).isNotEmpty;
  });

  testWidgets('unsupported multiline chemistry renders literal source', (
    tester,
  ) async {
    // Escaping a newline inside a raw fallback used to emit the
    // control word `\newline` glued to the next letter and crash the build.
    final controller = MathEditingController(
      initialLatex: '\\ce{\nH2O(solid)}',
    );
    await _pumpField(tester, controller);

    check(tester.takeException()).isNull;
    check(controller.document.root.children.single).isA<RawLatexNode>();
    check(controller.latex).equals('\\ce{\nH2O(solid)}');
  });

  testWidgets('group-only chemistry has a root hit box and selection', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x+$_groups+y');
    final chemistry = controller.document.root.children[2] as ChemistryNode;
    await _pumpField(tester, controller);
    final hitMap = _box(tester).hitMap;

    check(
      hitMap.hitBoxes.where(
        (hit) => hit.ref.nodeId == chemistry.id && !hit.ref.isRoot,
      ),
    ).isNotEmpty;
    check(hitMap.selectionRects(_selection(2))).isNotEmpty;
    check(controller.latex).equals('x+$_groups+y');
  });

  testWidgets('real tap and mouse drag place a caret and select chemistry', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'x+$_reaction+y');
    await _pumpField(tester, controller);
    final chemistry = controller.document.root.children[2] as ChemistryNode;
    final before = controller.latex;

    await tester.tapAt(_nodePoint(tester, chemistry.id));
    await tester.pump();
    check(controller.selection.isCollapsed).isTrue;
    check(controller.selection.extent.slotPath.isEmpty).isTrue;
    check(
      controller.selection.extent.offset >= 2 &&
          controller.selection.extent.offset <= 3,
    ).isTrue;

    final first = controller.document.root.children.first;
    final last = controller.document.root.children.last;
    await _mouseDrag(
      tester,
      _nodePoint(tester, first.id),
      _nodePoint(tester, last.id, last: true),
    );

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selectedLatex.contains(_reaction)).isTrue;
    check(controller.latex).equals(before);
  });

  testWidgets('double-tap, IME composition and commit preserve the source id', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _reaction);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    await _pumpField(tester, controller);
    final baseline = _doubleTapBaseline(controller);

    await _doubleTapNode(tester, chemistry.id);

    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    check(controller.document.root.children.single).isA<TextNode>();
    check(_sourceNode(controller, chemistry.id).id).equals(chemistry.id);
    check(_sourceOf(controller, chemistry.id)).equals(_reaction);
    check(_platformText(tester)).equals(_reaction);
    check(tester.testTextInput.isVisible).isTrue;
    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset).equals(_reaction.length);

    await _updatePlatform(
      tester,
      _editedReaction,
      composing: TextRange(start: 0, end: _editedReaction.length),
    );
    check(_sourceOf(controller, chemistry.id)).equals(_reaction);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;

    await _updatePlatform(tester, _editedReaction);
    check(_sourceOf(controller, chemistry.id)).equals(_editedReaction);
    await _done(tester);

    final committedChemistry =
        controller.document.root.children.single as ChemistryNode;
    check(committedChemistry.id).equals(chemistry.id);
    check(committedChemistry.latex).equals(_editedReaction);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.canUndo).isTrue;
    final committed = controller.value;

    await _press(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(baseline);
    await _press(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(committed);
  });

  testWidgets('Escape cancels a chemistry draft without history', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _reaction);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    await _pumpField(tester, controller);
    final baseline = _doubleTapBaseline(controller);
    await _doubleTapNode(tester, chemistry.id);
    await _updatePlatform(tester, _editedReaction);

    await _press(tester, LogicalKeyboardKey.escape);

    check(controller.value).equals(baseline);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(controller.canUndo).isFalse;
    check(controller.canRedo).isFalse;
    check(_platformText(tester)).equals(_reaction);
  });

  testWidgets('nested chemistry selects in its immediate parent slot', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{\ce{H2O}}{x}',
    );
    final fraction = controller.document.root.children.single as FractionNode;
    final chemistry = fraction.numerator.children.single as ChemistryNode;
    final denominator = fraction.denominator;
    await _pumpField(tester, controller);

    await _doubleTapNode(tester, chemistry.id);

    check(controller.selection.base.slotPath).deepEquals(<SlotSegment>[
      SlotSegment(fraction.id, 0),
      SlotSegment(chemistry.id, 0),
    ]);
    check(controller.selection.base.offset).equals(0);
    check(controller.selection.extent.offset)
        .equals(_sourceOf(controller, chemistry.id).characters.length);
    check(
      (controller.document.root.children.single as FractionNode).denominator,
    ).equals(denominator);

    await _updatePlatform(tester, r'\ce{Fe^{3+}}');
    await _done(tester);

    final updated = controller.document.root.children.single as FractionNode;
    final committed = updated.numerator.children.single as ChemistryNode;
    check(updated.id).equals(fraction.id);
    check(updated.denominator).equals(denominator);
    check(committed.id).equals(chemistry.id);
    check(committed.latex).equals(r'\ce{Fe^{3+}}');
  });

  testWidgets('group-only chemistry enters source mode inside a fraction', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{\ce{(H2O)(O2)}}{x}',
    );
    final fraction = controller.document.root.children.single as FractionNode;
    final chemistry = fraction.numerator.children.single as ChemistryNode;
    await _pumpField(tester, controller);

    await _doubleTapNode(tester, chemistry.id);

    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    check(controller.selection.base.slotPath).deepEquals(<SlotSegment>[
      SlotSegment(fraction.id, 0),
      SlotSegment(chemistry.id, 0),
    ]);
    check(_sourceOf(controller, chemistry.id)).equals(_groups);
    check((controller.document.root.children.single as FractionNode).id)
        .equals(fraction.id);
  });

  testWidgets('adjacent chemistry and raw nodes both enter source mode', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\ce{H2O}\mathbb{R}',
    );
    final chemistry = controller.document.root.children.first as ChemistryNode;
    final raw = controller.document.root.children.last as RawLatexNode;
    await _pumpField(tester, controller);

    await _doubleTapNode(tester, chemistry.id);
    check(_sourceOf(controller, chemistry.id)).equals(r'\ce{H2O}');
    await _press(tester, LogicalKeyboardKey.escape);

    await tester.pump(const Duration(milliseconds: 400));
    // This raw fragment has no tagged leaf. Its untagged line-end shell
    // exercises the adjacent source fallback rather than an exact raw hit.
    final box = _box(tester);
    final line = box.hitMap.lines.single.rect;
    final point = Offset(line.right - 1, line.center.dy);
    await _doubleTapAt(tester, box.localToGlobal(point));
    check(_sourceOf(controller, raw.id)).equals(r'\mathbb{R}');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
  });

  testWidgets('long-press keeps structural selection for nested chemistry', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{\ce{H2O}}{x}',
    );
    final fraction = controller.document.root.children.single as FractionNode;
    final chemistry = fraction.numerator.children.single as ChemistryNode;
    await _pumpField(tester, controller);

    await tester.longPressAt(_nodePoint(tester, chemistry.id));
    await tester.pump();

    check(controller.selection).equals(_selection(0));
    check(controller.document.root.children.single.id).equals(fraction.id);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(_allNodes(controller).whereType<TextNode>()).isEmpty;
  });

  testWidgets('read-only double-tap selects but cannot edit chemistry', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(initialLatex: _reaction);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    await _pumpField(tester, controller, readOnly: true, clipboard: clipboard);

    await _doubleTapNode(tester, chemistry.id);

    check(controller.selection).equals(_selection(0));
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(_allNodes(controller).whereType<TextNode>()).isEmpty;
    final baseline = _doubleTapBaseline(controller);
    await _press(tester, LogicalKeyboardKey.backspace);
    await _press(tester, LogicalKeyboardKey.keyA, character: 'a');
    check(controller.value).equals(baseline);

    await _press(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(clipboard.text).equals(_reaction);
  });

  testWidgets('read-only group-only chemistry selects and copies exactly', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(initialLatex: _groups);
    final chemistry = controller.document.root.children.single as ChemistryNode;
    await _pumpField(tester, controller, readOnly: true, clipboard: clipboard);

    check(_box(tester).hitMap.selectionRects(_selection(0))).isNotEmpty;
    await _doubleTapNode(tester, chemistry.id);
    check(controller.selection).equals(_selection(0));
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    check(_allNodes(controller).whereType<TextNode>()).isEmpty;

    await _press(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(clipboard.text).equals(_groups);
    check(controller.latex).equals(_groups);
  });

  testWidgets('clipboard shortcuts operate only on chemistry source text', (
    tester,
  ) async {
    final clipboard = InMemoryMathClipboard();
    final controller = MathEditingController(initialLatex: '$_reaction+x');
    final chemistry = controller.document.root.children.first as ChemistryNode;
    final siblings = controller.document.root.children
        .skip(1)
        .map((node) => node.id)
        .toList();
    await _pumpField(tester, controller, clipboard: clipboard);
    final baseline = _doubleTapBaseline(controller);
    await _doubleTapNode(tester, chemistry.id);

    await _press(
      tester,
      LogicalKeyboardKey.keyA,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await _press(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(clipboard.text).equals(_reaction);
    await _press(
      tester,
      LogicalKeyboardKey.keyX,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(_sourceOf(controller, chemistry.id)).isEmpty;
    check(controller.document.root.children.skip(1).map((node) => node.id))
        .deepEquals(siblings);

    await _press(
      tester,
      LogicalKeyboardKey.keyV,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    await tester.pump();
    check(_sourceOf(controller, chemistry.id)).equals(_reaction);
    check(controller.document.root.children.skip(1).map((node) => node.id))
        .deepEquals(siblings);
    await _done(tester);
    check(controller.value).equals(baseline);
    check(controller.canUndo).isFalse;
  });

  testWidgets('soft wrapping never splits the chemistry root group', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: '$_reaction+x+y');
    final before = controller.latex;
    await _pumpField(tester, controller, softWrap: true, width: 110);
    final hitMap = _box(tester).hitMap;

    check(hitMap.lines.length).isGreaterThan(1);
    check(hitMap.rootLineStarts.take(2).toList()).deepEquals(<int>[0, 1]);
    check(hitMap.lineForCaret(MathPosition(offset: 0))).equals(0);
    check(hitMap.lineForCaret(MathPosition(offset: 1))).isGreaterThan(0);
    check(controller.latex).equals(before);
    check(controller.document.root.children.first).isA<ChemistryNode>();
  });

  testWidgets('200% text scale enlarges chemistry without changing source', (
    tester,
  ) async {
    final normal = MathEditingController(
      initialLatex: _reaction,
      idNamespace: 'normal',
    );
    await _pumpField(tester, normal);
    final normalBox = _box(tester);
    final normalHit = normalBox.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == normal.document.root.children.single.id,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    final scaled = MathEditingController(
      initialLatex: _reaction,
      idNamespace: 'scaled',
    );
    await _pumpField(tester, scaled, textScale: 2);
    final scaledBox = _box(tester);
    final scaledHit = scaledBox.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == scaled.document.root.children.single.id,
    );

    check(scaledBox.style.fontSize).equals(40);
    check(scaledBox.size.height).isGreaterThan(normalBox.size.height);
    check(scaledHit.rect.width).isGreaterThan(normalHit.rect.width);
    check(scaled.latex).equals(_reaction);
    check(tester.takeException()).isNull;
  });

  testWidgets('unsupported chemistry enters raw mode and commits either type', (
    tester,
  ) async {
    const unsupported = r'\ce{H2O(solid)}';
    const supported = r'\ce{H2O(s)}';
    final controller = MathEditingController(initialLatex: unsupported);
    final raw = controller.document.root.children.single as RawLatexNode;
    await _pumpField(tester, controller);
    final baseline = _doubleTapBaseline(controller);

    check(raw.latex).equals(unsupported);
    await _doubleTapNode(tester, raw.id);
    check(_sourceOf(controller, raw.id)).equals(unsupported);
    await _updatePlatform(tester, supported);
    await _done(tester);

    final chemistry = controller.document.root.children.single as ChemistryNode;
    check(chemistry.id).equals(raw.id);
    check(chemistry.latex).equals(supported);
    await _press(
      tester,
      LogicalKeyboardKey.keyZ,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.value).equals(baseline);
    await _press(
      tester,
      LogicalKeyboardKey.keyY,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(controller.document.root.children.single).isA<ChemistryNode>();

    await tester.pump(const Duration(milliseconds: 400));
    await _doubleTapNode(tester, chemistry.id);
    await _updatePlatform(tester, unsupported);
    await _done(tester);

    final fallback = controller.document.root.children.single as RawLatexNode;
    check(fallback.id).equals(chemistry.id);
    check(fallback.latex).equals(unsupported);
    check(LatexCodec.encode(controller.document)).equals(unsupported);
  });
}
