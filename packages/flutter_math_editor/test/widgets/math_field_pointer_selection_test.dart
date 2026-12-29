import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/widgets/math_field_gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show renderNodesToBox;
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        FractionNode,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        RawLatexNode,
        ScriptNode,
        SlotSegment,
        SymbolKind,
        SymbolNode;

Widget _field(
  MathEditingController controller, {
  FocusNode? focusNode,
  bool readOnly = false,
}) => MaterialApp(
  home: Scaffold(
    body: MathField(
      key: const Key('field'),
      controller: controller,
      focusNode: focusNode,
      readOnly: readOnly,
    ),
  ),
);

Widget _gestureField({
  required MathDocument document,
  required ValueChanged<MathSelection> onSelectionChanged,
  required ValueChanged<MathSelection> onDoubleTap,
}) {
  RenderMathEditableBox? box;
  return MaterialApp(
    home: Scaffold(
      body: MathFieldGestures(
        getRenderBox: () => box,
        onSelectionChanged: onSelectionChanged,
        onInteractionStart: () {},
        onDoubleTap: onDoubleTap,
        child: RenderMathEditable(
          root: renderNodesToBox(
            KatexLowering.lower(document, forEditing: true),
          ),
          document: document,
          style: const MathRenderStyle(),
          onRenderObjectCreated: (created) => box = created,
        ),
      ),
    ),
  );
}

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

/// Centre of the first tagged atom matching [where], slightly inside its edge.
Offset _atomPoint(
  RenderMathEditableBox box,
  bool Function(HitBox hit) where, {
  bool after = false,
}) {
  final atom = box.hitMap.hitBoxes.firstWhere(
    (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null && where(hit),
  );
  final dx = after ? atom.rect.right - 1 : atom.rect.left + 1;
  return box.localToGlobal(Offset(dx, atom.rect.center.dy));
}

/// Drives two real touch taps within the platform double-tap timeout.
Future<void> _doubleTapAt(WidgetTester tester, Offset point) async {
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

/// Double-taps a raw child, proves source mode opened, then cancels it.
Future<void> _doubleTapRawAt(
  WidgetTester tester,
  MathEditingController controller,
  Offset point,
  MathSelection expected,
) async {
  final latex = controller.latex;
  await _doubleTapAt(tester, point);
  check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;

  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pump();

  check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  check(controller.latex).equals(latex);
  check(controller.selection).equals(expected);
}

/// Drives a real touch long-press drag from [start] to [end]. Ordinary touch
/// drags scroll; selection begins only after the long-press timeout.
Future<void> _longPressDrag(
  WidgetTester tester,
  Offset start,
  Offset end,
) async {
  final gesture = await tester.startGesture(start);
  await tester.pump(kLongPressTimeout);
  final delta = end - start;
  for (var step = 1; step <= 8; step++) {
    await gesture.moveTo(start + delta * (step / 8));
    await tester.pump();
  }
  await gesture.up();
  await tester.pump();
  await tester.pump();
}

/// Mouse drags retain immediate text-style selection without a long press.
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

void main() {
  testWidgets('a tap places the caret at the nearest laid-out position', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final atom = box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null,
    );

    await tester.tapAt(
      box.localToGlobal(Offset(atom.rect.right - 1, atom.rect.center.dy)),
    );
    await tester.pump();

    check(controller.selection.extent)
        .equals(moveRight(controller.document, atom.position));
    check(controller.selection.isCollapsed).isTrue;
  });

  testWidgets(
    'a touch long-press drag keeps raw endpoints across a nested fraction, '
    'root and script',
    (tester) async {
      final controller = MathEditingController(
        initialLatex: r'\frac{\sqrt{a}}{b}+c^2',
      );
      await tester.pumpWidget(_field(controller));
      final box = _box(tester);

      // The fraction owns the root slot 0; the script owns root slot 1.
      final fraction = controller.document.root.children.first;
      final script = controller.document.root.children.last;
      final start = _atomPoint(
        box,
        (hit) =>
            hit.position.slotPath.length > 1 &&
            hit.position.slotPath.first.nodeId == fraction.id &&
            hit.position.slotPath.first.slotIndex == 0,
      ); // inside the sqrt in the numerator
      final end = _atomPoint(
        box,
        (hit) =>
            hit.position.slotPath.isNotEmpty &&
            hit.position.slotPath.first.nodeId == script.id,
        after: true,
      );

      final startPosition = box.hitMap.resolveTap(box.globalToLocal(start));
      final endPosition = box.hitMap.resolveTap(box.globalToLocal(end));
      await _longPressDrag(tester, start, end);

      final selection = controller.selection;
      check(selection.isCollapsed).isFalse;
      check(selection.base).equals(startPosition);
      check(selection.extent).equals(endPosition);
      check(selection.base.slotPath).isNotEmpty;
      check(selection.extent.slotPath).isNotEmpty;
      // Editing and highlighting still see the whole top-level structures.
      check(selection.normalized(controller.document)).equals(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 4),
        ),
      );
      check(controller.selectedLatex).equals(r'\frac{\sqrt{a}}{b}+c^2');
    },
  );

  testWidgets('a mouse drag selects without a long press', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final start = _atomPoint(box, (hit) => hit.position.offset == 0);
    final end = _atomPoint(box, (hit) => hit.position.offset == 1, after: true);
    final startPosition = box.hitMap.resolveTap(box.globalToLocal(start));
    final endPosition = box.hitMap.resolveTap(box.globalToLocal(end));

    await _mouseDrag(tester, start, end);

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selection.base).equals(startPosition);
    check(controller.selection.extent).equals(endPosition);
    check(controller.selectedLatex).equals('ab');
  });

  testWidgets('a mouse drag selects vertically across fraction slots', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final start = _atomPoint(
      box,
      (hit) =>
          hit.position.slotPath.isNotEmpty &&
          hit.position.slotPath.last.slotIndex == 0,
    );
    final end = _atomPoint(
      box,
      (hit) =>
          hit.position.slotPath.isNotEmpty &&
          hit.position.slotPath.last.slotIndex == 1,
      after: true,
    );
    final startPosition = box.hitMap.resolveTap(box.globalToLocal(start));
    final endPosition = box.hitMap.resolveTap(box.globalToLocal(end));

    await _mouseDrag(tester, start, end);

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selection.base).equals(startPosition);
    check(controller.selection.extent).equals(endPosition);
    check(controller.selection.base.slotPath).isNotEmpty;
    check(controller.selection.extent.slotPath).isNotEmpty;
    check(controller.selectedLatex).equals(r'\frac{a}{b}');
  });

  testWidgets('double-tap selects the tapped atom', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final atom = box.hitMap.hitBoxes.firstWhere(
      (hit) =>
          !hit.ref.isRoot &&
          hit.ref.slotIndex == null &&
          hit.position.offset == 1,
    );

    await tester.tapAt(box.localToGlobal(atom.rect.center));
    await tester.pump();
    await tester.tapAt(box.localToGlobal(atom.rect.center));
    await tester.pump();
    await tester.pump();

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selectedLatex).equals('b');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('double-tap selects the tapped structure', (tester) async {
    final controller = MathEditingController(initialLatex: r'\frac{a}{b}+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);

    // Tap just before the fraction resolves to the root caret at offset 0.
    final root = box.hitMap.rootCaretRect;
    final point = box.localToGlobal(Offset(root.left + 1, root.center.dy));

    await tester.tapAt(point);
    await tester.pump();
    await tester.tapAt(point);
    await tester.pump();
    await tester.pump();

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selectedLatex).equals(r'\frac{a}{b}');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('double-tap selects a root raw atom', (tester) async {
    const source = r'\mathbb{R}';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final raw = controller.document.root.children.single;
    check(raw).isA<RawLatexNode>();
    check((raw as RawLatexNode).latex).equals(source);
    final point = _atomPoint(box, (hit) => hit.ref.nodeId == raw.id);
    final expected = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );

    await _doubleTapRawAt(tester, controller, point, expected);

    check(controller.selection).equals(expected);
    check(controller.selectedLatex).equals(source);
  });

  testWidgets('double-tap selects nested raw in its immediate parent slot', (
    tester,
  ) async {
    const source = r'\frac{\mathbb{R}}{b}';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final fraction = controller.document.root.children.single;
    check(fraction).isA<FractionNode>();
    final raw = (fraction as FractionNode).numerator.children.single;
    check(raw).isA<RawLatexNode>();
    final point = _atomPoint(box, (hit) => hit.ref.nodeId == raw.id);
    final path = <SlotSegment>[SlotSegment(fraction.id, 0)];
    final expected = MathSelection(
      base: MathPosition(slotPath: path, offset: 0),
      extent: MathPosition(slotPath: path, offset: 1),
    );

    await _doubleTapRawAt(tester, controller, point, expected);

    check(controller.selection).equals(expected);
    check(controller.selectedLatex).equals(r'\mathbb{R}');
  });

  testWidgets('double-tap selects nested multi-atom raw from its tagged leaf', (
    tester,
  ) async {
    const source = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    final fraction = FractionNode(
      id: 'fraction',
      numerator: MathSlot([
        SymbolNode(id: 'prefix', value: 'a', kind: SymbolKind.variable),
        raw,
      ]),
      denominator: MathSlot([
        SymbolNode(id: 'suffix', value: 'b', kind: SymbolKind.variable),
      ]),
    );
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([fraction])),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final rawHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == raw.id)
        .toList();
    check(rawHits.length).equals(1);
    final rawHit = rawHits.single;
    final localPoint = rawHit.rect.center;
    final path = <SlotSegment>[SlotSegment(fraction.id, 0)];
    final expected = MathSelection(
      base: MathPosition(slotPath: path, offset: 1),
      extent: MathPosition(slotPath: path, offset: 2),
    );
    check(rawHit.position).equals(expected.base);
    check(box.hitMap.hitTest(localPoint)).equals(rawHit);

    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(localPoint),
      expected,
    );

    check(controller.selection).equals(expected);
    check(controller.selectedLatex).equals(source);
  });

  for (final (label, createNeighbor) in <(String, MathNode Function())>[
    (
      'symbol',
      () => SymbolNode(id: 'neighbor', value: 'b', kind: SymbolKind.variable),
    ),
    (
      'script',
      () => ScriptNode(
        id: 'neighbor',
        superscript: MathSlot([
          SymbolNode(id: 'exponent', value: '2', kind: SymbolKind.number),
        ]),
      ),
    ),
    (
      'structure',
      () => FractionNode(
        id: 'neighbor',
        numerator: MathSlot([
          SymbolNode(id: 'numerator', value: 'a', kind: SymbolKind.variable),
        ]),
        denominator: MathSlot([
          SymbolNode(id: 'denominator', value: 'b', kind: SymbolKind.variable),
        ]),
      ),
    ),
  ]) {
    testWidgets('double-tap after raw selects the adjacent $label', (
      tester,
    ) async {
      final controller = MathEditingController();
      final raw = RawLatexNode(id: 'raw', latex: r'\mathbb{R}');
      final neighbor = createNeighbor();
      controller.value = EditorState(
        document: MathDocument(root: MathSlot([raw, neighbor])),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      await tester.pumpWidget(_field(controller));
      final box = _box(tester);
      final hit = box.hitMap.hitBoxes.firstWhere(
        (candidate) =>
            candidate.ref.nodeId == neighbor.id ||
            candidate.position.slotPath.any(
              (segment) => segment.nodeId == neighbor.id,
            ),
      );

      await _doubleTapAt(tester, box.localToGlobal(hit.rect.center));

      check(controller.selection).equals(
        MathSelection(
          base: MathPosition(offset: 1),
          extent: MathPosition(offset: 2),
        ),
      );
      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    });
  }

  testWidgets('double-tap callback reports the raw selection after the field '
      'selection update', (tester) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{\mathbb{R}}{b}',
    );
    final fraction = controller.document.root.children.single;
    final raw = (fraction as FractionNode).numerator.children.single;
    final path = <SlotSegment>[SlotSegment(fraction.id, 0)];
    final expected = MathSelection(
      base: MathPosition(slotPath: path, offset: 0),
      extent: MathPosition(slotPath: path, offset: 1),
    );
    final events = <String>[];
    final selections = <MathSelection>[];
    MathSelection? doubleTapSelection;
    await tester.pumpWidget(
      _gestureField(
        document: controller.document,
        onSelectionChanged: (selection) {
          events.add('selection');
          selections.add(selection);
        },
        onDoubleTap: (selection) {
          events.add('double-tap');
          doubleTapSelection = selection;
        },
      ),
    );
    final box = _box(tester);
    final point = _atomPoint(box, (hit) => hit.ref.nodeId == raw.id);

    await tester.tapAt(point);
    await tester.pump();
    check(events).deepEquals(<String>['selection']);
    check(doubleTapSelection).isNull;

    await tester.tapAt(point);
    await tester.pump();
    await tester.pump();
    check(events).deepEquals(<String>['selection', 'selection', 'double-tap']);
    check(selections.last).equals(expected);
    check(doubleTapSelection).equals(expected);
  });

  testWidgets('double-tap on a non-raw nested atom keeps the top-level '
      'structure selection', (tester) async {
    const source = r'\frac{a}{b}+c';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final fraction = controller.document.root.children.first;
    final point = _atomPoint(
      box,
      (hit) =>
          hit.position.slotPath.isNotEmpty &&
          hit.position.slotPath.first.nodeId == fraction.id,
    );

    await _doubleTapAt(tester, point);

    check(controller.selection).equals(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    check(controller.selectedLatex).equals(r'\frac{a}{b}');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('double-tap selects a multi-atom raw node from its tagged leaf', (
    tester,
  ) async {
    const source = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final raw = controller.document.root.children.single;
    check(raw).isA<RawLatexNode>();
    check((raw as RawLatexNode).latex).equals(source);
    final rawHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == raw.id)
        .toList();
    check(rawHits.length).equals(1);
    final expected = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );

    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(rawHits.single.rect.center),
      expected,
    );

    check(controller.selection).equals(expected);
    check(controller.selectedLatex).equals(source);
  });

  testWidgets('double-tap selects each adjacent raw node', (tester) async {
    const firstSource = r'\mathbb{R}';
    const secondSource = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController();
    final first = RawLatexNode(id: 'raw-first', latex: firstSource);
    final second = RawLatexNode(id: 'raw-second', latex: secondSource);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([first, second])),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final children = controller.document.root.children;
    check(children.length).equals(2);
    check(children.first).isA<RawLatexNode>();
    check(children.last).isA<RawLatexNode>();
    final secondHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == children.last.id)
        .toList();
    check(secondHits.length).equals(1);
    final firstHit = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == children.first.id,
    );
    final firstExpected = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );
    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(firstHit.rect.center),
      firstExpected,
    );
    check(controller.selection).equals(firstExpected);
    check(controller.selectedLatex).equals(firstSource);

    final secondExpected = MathSelection(
      base: MathPosition(offset: 1),
      extent: MathPosition(offset: 2),
    );
    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(secondHits.single.rect.center),
      secondExpected,
    );

    check(controller.selection).equals(secondExpected);
    check(controller.selectedLatex).equals(secondSource);
  });

  testWidgets(
    'double-tap on a raw suffix before another raw selects its owner',
    (tester) async {
      const source = r'\mathbb{R}\tag{1}\left(y\right)';
      final controller = MathEditingController();
      final first = RawLatexNode(id: 'raw-first', latex: source);
      final second = RawLatexNode(id: 'raw-second', latex: source);
      controller.value = EditorState(
        document: MathDocument(root: MathSlot([first, second])),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      await tester.pumpWidget(_field(controller));
      final box = _box(tester);
      final fontSize = box.style.fontSize;
      final firstWidth =
          renderNodesToBox(
            KatexLowering.lower(MathDocument(root: MathSlot([first]))),
          ).width *
          fontSize;
      final localPoint = Offset(firstWidth - 2, box.size.height * 0.5);
      check(box.hitMap.hitTest(localPoint)).isNull;
      check(box.hitMap.resolveTap(localPoint)).equals(MathPosition(offset: 1));
      final expected = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      );

      await _doubleTapRawAt(
        tester,
        controller,
        box.localToGlobal(localPoint),
        expected,
      );

      check(controller.selection).equals(expected);
      check(controller.selectedLatex).equals(source);
    },
  );

  testWidgets('double-tap selects a sole multi-atom raw numerator', (
    tester,
  ) async {
    const source = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController();
    final raw = RawLatexNode(id: 'raw', latex: source);
    final fraction = FractionNode(
      id: 'fraction',
      numerator: MathSlot([raw]),
      denominator: MathSlot([
        SymbolNode(id: 'suffix', value: 'b', kind: SymbolKind.variable),
      ]),
    );
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([fraction])),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final path = <SlotSegment>[SlotSegment(fraction.id, 0)];
    final expected = MathSelection(
      base: MathPosition(slotPath: path, offset: 0),
      extent: MathPosition(slotPath: path, offset: 1),
    );
    final point = box.localToGlobal(
      Offset(box.size.width * 0.5, box.size.height * 0.2),
    );

    await _doubleTapRawAt(tester, controller, point, expected);

    check(controller.selection).equals(expected);
    check(controller.selectedLatex).equals(source);
    final rawHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == raw.id)
        .toList();
    check(rawHits.length).equals(1);
    check(rawHits.single.position)
        .equals(MathPosition(slotPath: path, offset: 0));
  });

  testWidgets('double-tap selects each fully untagged adjacent raw node', (
    tester,
  ) async {
    const firstSource = 'xy';
    const secondSource = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController();
    final first = RawLatexNode(id: 'raw-first', latex: firstSource);
    final second = RawLatexNode(id: 'raw-second', latex: secondSource);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot([first, second])),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final children = controller.document.root.children;
    check(children.length).equals(2);
    check(children.first).isA<RawLatexNode>();
    check(children.last).isA<RawLatexNode>();
    final fontSize = box.style.fontSize;
    final firstWidth =
        renderNodesToBox(
          KatexLowering.lower(MathDocument(root: MathSlot([first]))),
        ).width *
        fontSize;
    final y = box.size.height * 0.5;

    final firstExpected = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );
    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(Offset(firstWidth * 0.5, y)),
      firstExpected,
    );
    check(controller.selection).equals(firstExpected);
    check(controller.selectedLatex).equals(firstSource);

    final secondExpected = MathSelection(
      base: MathPosition(offset: 1),
      extent: MathPosition(offset: 2),
    );
    await _doubleTapRawAt(
      tester,
      controller,
      box.localToGlobal(Offset(firstWidth + 1, y)),
      secondExpected,
    );
    check(controller.selection).equals(secondExpected);
    check(controller.selectedLatex).equals(secondSource);
    final firstHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == first.id)
        .toList();
    final secondHits = box.hitMap.hitBoxes
        .where((hit) => hit.ref.nodeId == second.id)
        .toList();
    check(firstHits.length).equals(1);
    check(secondHits.length).equals(1);
    check(firstHits.single.position).equals(MathPosition(offset: 0));
    check(secondHits.single.position).equals(MathPosition(offset: 1));
  });

  testWidgets('a read-only field still selects raw on double-tap', (
    tester,
  ) async {
    const source = r'\mathbb{R}';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller, readOnly: true));
    final box = _box(tester);
    final raw = controller.document.root.children.single;
    final point = _atomPoint(box, (hit) => hit.ref.nodeId == raw.id);

    await _doubleTapAt(tester, point);

    check(controller.selection).equals(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    check(controller.selectedLatex).equals(source);
    check(controller.latex).equals(source);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('long-press on nested raw keeps the top-level selection', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const source = r'\frac{\mathbb{R}}{b}';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final fraction = controller.document.root.children.single;
    final raw = (fraction as FractionNode).numerator.children.single;
    final point = _atomPoint(box, (hit) => hit.ref.nodeId == raw.id);

    await tester.longPressAt(point);
    await tester.pump();
    await tester.pump();

    check(controller.selection).equals(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );
    check(controller.selectedLatex).equals(source);
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
  });

  testWidgets('long-press on touch starts a selection and shows handles', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: 'ab+c');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final atom = box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null,
    );

    // A long press is a down held past the long-press timeout.
    await tester.longPressAt(box.localToGlobal(atom.rect.center));
    await tester.pump();
    await tester.pump();

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selectedLatex).equals('a');
    check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
    expect(find.byKey(mathSelectionBaseHandleKey), findsOneWidget);
    expect(find.byKey(mathSelectionExtentHandleKey), findsOneWidget);
  });

  testWidgets('the toolbar needs focus, a non-collapsed selection and a touch '
      'platform', (tester) async {
    final controller = MathEditingController(initialLatex: 'ab');
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    Future<void> pumpField() async {
      await tester.pumpWidget(_field(controller, focusNode: focusNode));
      await tester.pump();
      await tester.pump();
    }

    void selectRange() {
      controller.selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      );
    }

    // Desktop + focused + non-collapsed: no toolbar.
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await pumpField();
    focusNode.requestFocus();
    selectRange();
    await tester.pump();
    await tester.pump();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

    // Touch + focused + non-collapsed: toolbar appears.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await pumpField();
    focusNode.requestFocus();
    await tester.pump();
    selectRange();
    await tester.pump();
    await tester.pump();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);

    // Touch + unfocused + non-collapsed: no toolbar.
    focusNode.unfocus();
    await tester.pump();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);

    // Touch + focused + collapsed: no toolbar.
    focusNode.requestFocus();
    await tester.pump();
    controller.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    await tester.pump();
    expect(find.byType(AdaptiveTextSelectionToolbar), findsNothing);
  });
}
