import 'dart:ui' show PointerDeviceKind;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, TextEditingValue, TextRange, TextSelection;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart'
    show MathFieldState;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
import 'package:math_editor_core/math_editor_core.dart'
    show
        EditorState,
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        MatrixNode,
        RadicalNode,
        RawLatexNode,
        SymbolKind,
        SymbolNode;

import '../support/selection_grips.dart';
import 'soft_wrap_test_support.dart';

class _AncestorIntent extends Intent {
  const _AncestorIntent(this.name);

  final String name;
}

Future<Map<String, int>> _pumpWithAncestor(
  WidgetTester tester,
  MathEditingController controller,
  FocusNode focus,
) async {
  final counts = <String, int>{'up': 0, 'down': 0};
  final shortcuts = <LogicalKeySet, Intent>{
    LogicalKeySet(LogicalKeyboardKey.arrowUp): const _AncestorIntent('up'),
    LogicalKeySet(LogicalKeyboardKey.arrowDown): const _AncestorIntent('down'),
  };
  final actions = <Type, Action<Intent>>{
    _AncestorIntent: CallbackAction<_AncestorIntent>(
      onInvoke: (intent) => counts[intent.name] = counts[intent.name]! + 1,
    ),
  };
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Shortcuts(
          shortcuts: shortcuts,
          child: Actions(
            actions: actions,
            child: SizedBox(
              width: 120,
              height: 150,
              child: MathField(
                controller: controller,
                focusNode: focus,
                softWrap: true,
                style: const MathFieldStyle(fontSize: 20),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await focusField(tester, focus);
  return counts;
}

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
  await settleScroll(tester);
}

MathSelection _childSelection(int index) => MathSelection(
  base: MathPosition(offset: index),
  extent: MathPosition(offset: index + 1),
);

void main() {
  testWidgets('mouse selection crosses wrapped visual lines', (tester) async {
    final controller = MathEditingController(initialLatex: 'a+b+c+d+e+f');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 105,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final first = atom(box, (hit) => hit.position.offset == 0);
    final last = atom(
      box,
      (hit) => hit.position.offset == controller.document.root.length - 1,
    );
    check(box.hitMap.lineForCaret(first.position))
        .isLessThan(box.hitMap.lineForCaret(last.position));
    final start = atomPoint(box, first);
    final end = atomPoint(box, last, after: true);
    await _mouseDrag(tester, start, end);

    check(controller.selection.isCollapsed).isFalse;
    check(box.hitMap.lineForCaret(controller.selection.base))
        .isLessThan(box.hitMap.lineForCaret(controller.selection.extent));
    check(controller.selectedLatex).endsWith('f');
  });

  testWidgets('tall wrapped lines keep pointer selection on the painted line', (
    tester,
  ) async {
    const source = r'\begin{pmatrix}a&b\\c&d\\e&f\\g&h\end{pmatrix}+x';
    final controller = MathEditingController(initialLatex: source);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 50,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    check(box.hitMap.lines.length).equals(2);
    check(box.hitMap.lines[0].rect.height)
        .isGreaterThan(box.hitMap.lines[1].rect.height);
    final matrixHits = box.hitMap.hitBoxes
        .where(
          (hit) =>
              hit.line == 0 &&
              hit.position.slotPath.isNotEmpty &&
              hit.ref.slotIndex == null,
        )
        .toList();
    check(matrixHits.length).isGreaterThan(1);
    final bottom = matrixHits.reduce(
      (left, right) => left.rect.bottom > right.rect.bottom ? left : right,
    );
    final point = Offset(bottom.rect.left + 1, bottom.rect.bottom - 1);
    check(bottom.rect.contains(point)).isTrue;
    check(box.hitMap.lineForPoint(point)).equals(0);
    final globalPoint = box.localToGlobal(point);

    await tester.tapAt(globalPoint);
    await settleScroll(tester);
    check(controller.selection)
        .equals(MathSelection.collapsed(bottom.position));

    await tester.pump(const Duration(milliseconds: 600));
    await doubleTapAt(tester, globalPoint);
    final matrixSelection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );
    check(controller.selection).equals(matrixSelection);

    await press(tester, LogicalKeyboardKey.home);
    await tester.longPressAt(globalPoint);
    await settleScroll(tester);
    check(controller.selection).equals(matrixSelection);
  });

  testWidgets('overlapping explicit raw lines resolve painted hits in both '
      'wrap modes', (tester) async {
    final controller = MathEditingController();
    controller.value = EditorState(
      document: MathDocument(
        root: MathSlot(<MathNode>[
          RawLatexNode(id: 'lines', latex: r'i\\[-1em]'),
          SymbolNode(id: 'wide', value: 'W', kind: SymbolKind.variable),
        ]),
      ),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    for (final softWrap in <bool>[false, true]) {
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focus,
          softWrap: softWrap,
          width: 200,
        ),
      );
      await focusField(tester, focus);
      final box = renderBox(tester);
      check(box.hitMap.lines.length).equals(2);
      final wide = box.hitMap.hitBoxes.firstWhere(
        (hit) => hit.ref.nodeId == 'wide',
      );
      check(wide.line).equals(1);
      final overlap = box.hitMap.lines[0].rect.intersect(wide.rect);
      check(overlap.height).isGreaterThan(0);
      final point = Offset(
        box.hitMap.lines[0].rect.right + 1,
        overlap.center.dy,
      );
      check(wide.rect.contains(point)).isTrue;
      check(point.dy).isGreaterThan(box.hitMap.lines[0].rect.top);
      check(point.dy).isLessThan(box.hitMap.lines[0].rect.bottom);
      check(box.hitMap.lines[1].rect.contains(point)).isTrue;
      check(point.dx).isGreaterThan(box.hitMap.lines[0].rect.right);
      check(box.hitMap.lineForPoint(point)).equals(1);

      await tester.tapAt(box.localToGlobal(point));
      await settleScroll(tester);
      check(controller.selection)
          .equals(MathSelection.collapsed(MathPosition(offset: 1)));
    }
  });

  testWidgets('untagged structure shells resolve pointer gestures on '
      'overlapping explicit lines', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    MathSlot cell(String id, String value) => MathSlot(<MathNode>[
      SymbolNode(id: id, value: value, kind: SymbolKind.variable),
    ]);
    final matrix = MatrixNode(
      id: 'matrix',
      environment: 'pmatrix',
      rows: <List<MathSlot>>[
        <MathSlot>[cell('w', 'W'), cell('x', 'x')],
        <MathSlot>[cell('a', 'a'), cell('b', 'b')],
      ],
    );
    final controller = MathEditingController();
    controller.value = EditorState(
      document: MathDocument(
        root: MathSlot(<MathNode>[
          RawLatexNode(id: 'lines', latex: r'i\\[-1em]'),
          matrix,
        ]),
      ),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    for (final softWrap in <bool>[false, true]) {
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focus,
          softWrap: softWrap,
          width: 240,
        ),
      );
      await focusField(tester, focus);
      await tester.pump(const Duration(milliseconds: 600));
      final box = renderBox(tester);
      check(box.hitMap.lines.length).equals(2);
      final overlap = box.hitMap.lines[0].rect.intersect(
        box.hitMap.lines[1].rect,
      );
      check(overlap.height).isGreaterThan(0);
      final point = Offset(
        box.hitMap.lines[1].rect.right - 1,
        overlap.center.dy,
      );
      check(box.hitMap.lines[1].rect.contains(point)).isTrue;
      check(point.dx).isGreaterThan(box.hitMap.lines[0].rect.right);
      check(box.hitMap.hitTest(point)).isNull;
      check(box.hitMap.lineForPoint(point)).equals(1);
      final globalPoint = box.localToGlobal(point);
      final matrixSelection = MathSelection(
        base: MathPosition(offset: 1),
        extent: MathPosition(offset: 2),
      );

      await press(tester, LogicalKeyboardKey.home);
      await tester.tapAt(globalPoint);
      await settleScroll(tester);
      check(controller.selection)
          .equals(MathSelection.collapsed(MathPosition(offset: 2)));

      await tester.pump(const Duration(milliseconds: 600));
      await doubleTapAt(tester, globalPoint);
      check(controller.selection).equals(matrixSelection);

      await press(tester, LogicalKeyboardKey.home);
      await tester.longPressAt(globalPoint);
      await settleScroll(tester);
      check(controller.selection).equals(matrixSelection);

      controller.selection = _childSelection(0);
      await settleScroll(tester);
      await dragGripTo(
        tester,
        mathSelectionExtentHandleKey,
        globalPoint,
        selection: controller.selection,
      );
      await settleScroll(tester);
      check(controller.selection.base).equals(MathPosition(offset: 0));
      check(controller.selection.extent).equals(MathPosition(offset: 2));
    }
  });

  testWidgets('painted SVG and enclosure strokes resolve pointer gestures '
      'on overlapping explicit lines', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final cases = <(String, MathNode, double)>[
      (
        'SVG radical',
        RadicalNode(
          id: 'radical',
          radicand: MathSlot(<MathNode>[
            SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
          ]),
        ),
        2,
      ),
      ('enclosure', RawLatexNode(id: 'boxed', latex: r'\boxed{a}+b'), 0.5),
    ];
    for (final (label, node, pointX) in cases) {
      final controller = MathEditingController();
      controller.value = EditorState(
        document: MathDocument(
          root: MathSlot(<MathNode>[
            RawLatexNode(id: 'lines', latex: r'i\\[-1em]'),
            node,
          ]),
        ),
        selection: MathSelection.collapsed(MathPosition(offset: 0)),
      );
      final focus = FocusNode();
      addTearDown(focus.dispose);
      for (final softWrap in <bool>[false, true]) {
        await tester.pumpWidget(
          softWrapFieldHost(
            controller,
            focusNode: focus,
            softWrap: softWrap,
            width: 240,
          ),
        );
        await focusField(tester, focus);
        await tester.pump(const Duration(milliseconds: 600));
        final box = renderBox(tester);
        check(box.hitMap.lines.length, because: label).equals(2);
        final overlap = box.hitMap.lines[0].rect.intersect(
          box.hitMap.lines[1].rect,
        );
        check(overlap.height, because: label).isGreaterThan(0);
        final point = Offset(
          box.hitMap.lines[1].rect.left + pointX,
          overlap.center.dy,
        );
        check(box.hitMap.lines[1].rect.contains(point), because: label).isTrue;
        check(
          point.dy,
          because: label,
        ).isGreaterThan(box.hitMap.lines[0].rect.top);
        check(
          point.dy,
          because: label,
        ).isLessThan(box.hitMap.lines[0].rect.bottom);
        check(box.hitMap.hitTest(point, line: 1), because: label).isNull;
        check(box.hitMap.lineForPoint(point), because: label).equals(1);
        final globalPoint = box.localToGlobal(point);
        final nodeSelection = MathSelection(
          base: MathPosition(offset: 1),
          extent: MathPosition(offset: 2),
        );
        bool targetsPaintedNode(MathPosition position) =>
            position.slotPath.isEmpty
            ? position.offset == 1
            : position.slotPath.first.nodeId == node.id;

        await press(tester, LogicalKeyboardKey.home);
        await tester.tapAt(globalPoint);
        await settleScroll(tester);
        check(
          targetsPaintedNode(controller.selection.extent),
          because: label,
        ).isTrue;
        check(
          box.hitMap.lineForCaret(controller.selection.extent),
          because: label,
        ).equals(1);

        await tester.pump(const Duration(milliseconds: 600));
        await doubleTapAt(tester, globalPoint);
        if (node is RawLatexNode) {
          check(
            ControllerHostBinding.of(controller).hasTransientEdit,
            because: label,
          ).isTrue;
          check(
            controller.document.root.children[1].id,
            because: label,
          ).equals(node.id);
          await press(tester, LogicalKeyboardKey.escape);
          check(
            ControllerHostBinding.of(controller).hasTransientEdit,
            because: label,
          ).isFalse;
        } else {
          check(controller.selection, because: label).equals(nodeSelection);
        }

        await press(tester, LogicalKeyboardKey.home);
        await tester.pump();
        check(find.byKey(mathSelectionExtentHandleKey).evaluate()).isEmpty;
        check(
          box.hitMap.lineForPoint(box.globalToLocal(globalPoint)),
          because: '$label/$softWrap before long press',
        ).equals(1);
        await tester.longPressAt(globalPoint);
        await settleScroll(tester);
        check(
          controller.selection,
          because: '$label/$softWrap long press',
        ).equals(nodeSelection);

        controller.selection = _childSelection(0);
        await settleScroll(tester);
        await dragGripTo(
          tester,
          mathSelectionExtentHandleKey,
          globalPoint,
          selection: controller.selection,
        );
        await settleScroll(tester);
        check(
          controller.selection.base,
          because: label,
        ).equals(MathPosition(offset: 0));
        check(
          targetsPaintedNode(controller.selection.extent),
          because: label,
        ).isTrue;
        check(
          box.hitMap.lineForCaret(controller.selection.extent),
          because: label,
        ).equals(1);
      }
    }
  });

  testWidgets('touch long-press selection crosses wrapped visual lines', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'a+b+c+d+e+f');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 105,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final first = atom(box, (hit) => hit.position.offset == 0);
    final last = atom(
      box,
      (hit) => hit.position.offset == controller.document.root.length - 1,
    );
    final start = atomPoint(box, first);
    final end = atomPoint(box, last, after: true);
    final expectedBase = box.hitMap.resolveTap(box.globalToLocal(start));
    final expectedExtent = box.hitMap.resolveTap(box.globalToLocal(end));

    await touchDrag(tester, start, end, longPress: true);

    check(controller.selection.base).equals(expectedBase);
    check(controller.selection.extent).equals(expectedExtent);
    check(controller.selection.isCollapsed).isFalse;
  });

  testWidgets('Up/Down uses nearest x and Shift keeps the original base', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'a+bb+ccc+d+e');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 110,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final startHit = atom(box, (hit) => hit.position.offset == 2);
    await tester.tapAt(atomPoint(box, startHit));
    await settleScroll(tester);
    final start = controller.selection.extent;
    final down = box.hitMap.resolveVerticalMove(start, up: false);
    check(down).isNotNull;
    final targetLine = box.hitMap.lineForCaret(down!);
    final startX = box.hitMap.caretRect(start).left;
    final candidates =
        <MathPosition>[
              for (
                var offset = 0;
                offset <= controller.document.root.length;
                offset++
              )
                MathPosition(offset: offset),
            ]
            .where(
              (position) => box.hitMap.lineForCaret(position) == targetLine,
            )
            .toList();
    var nearest = candidates.first;
    var nearestDistance = (box.hitMap.caretRect(nearest).left - startX).abs();
    for (final candidate in candidates.skip(1)) {
      final distance = (box.hitMap.caretRect(candidate).left - startX).abs();
      if (distance < nearestDistance) {
        nearest = candidate;
        nearestDistance = distance;
      }
    }
    check(down).equals(nearest);

    await press(
      tester,
      LogicalKeyboardKey.arrowDown,
      modifier: LogicalKeyboardKey.shiftLeft,
    );
    check(controller.selection.base).equals(start);
    check(controller.selection.extent).equals(down);
  });

  testWidgets('visual top/bottom keys fall through to an ancestor', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'a+b+c+d+e+f+g+h');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final counts = await _pumpWithAncestor(tester, controller, focus);
    final box = renderBox(tester);
    check(box.hitMap.lines.length).isGreaterThan(1);

    await press(tester, LogicalKeyboardKey.home);
    await press(tester, LogicalKeyboardKey.arrowUp);
    check(counts['up']).equals(1);
    check(controller.selection.extent).equals(MathPosition(offset: 0));

    await press(tester, LogicalKeyboardKey.end);
    await press(tester, LogicalKeyboardKey.arrowDown);
    check(counts['down']).equals(1);
    check(controller.selection.extent)
        .equals(MathPosition(offset: controller.document.root.length));

    await press(tester, LogicalKeyboardKey.home);
    final topLine = box.hitMap.lineForCaret(controller.selection.extent);
    await press(tester, LogicalKeyboardKey.arrowDown);
    check(counts['down']).equals(1);
    check(box.hitMap.lineForCaret(controller.selection.extent))
        .isGreaterThan(topLine);
  });

  testWidgets(
    'structural Up/Down and matrix arrows still work while wrapping',
    (tester) async {
      final fractionController = MathEditingController(
        initialLatex: r'\frac{a}{b}+c',
      );
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        softWrapFieldHost(
          fractionController,
          focusNode: focus,
          softWrap: true,
          width: 140,
        ),
      );
      await focusField(tester, focus);
      var box = renderBox(tester);
      final numerator = atom(
        box,
        (hit) =>
            hit.position.slotPath.isNotEmpty &&
            hit.position.slotPath.last.slotIndex == 0,
      );
      await tester.tapAt(atomPoint(box, numerator));
      await settleScroll(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      check(fractionController.selection.extent.slotPath.last.slotIndex)
          .equals(1);

      final matrixController = MathEditingController(
        initialLatex: r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      await tester.pumpWidget(
        softWrapFieldHost(
          matrixController,
          focusNode: focus,
          softWrap: true,
          width: 240,
        ),
      );
      await press(tester, LogicalKeyboardKey.home);
      box = renderBox(tester);
      final firstCell = atom(
        box,
        (hit) =>
            hit.position.slotPath.isNotEmpty &&
            hit.position.slotPath.last.slotIndex == 0,
      );
      await tester.tapAt(atomPoint(box, firstCell, after: true));
      await settleScroll(tester);
      await press(tester, LogicalKeyboardKey.arrowRight);
      check(matrixController.selection.extent.slotPath.last.slotIndex)
          .equals(1);
    },
  );

  testWidgets('selection handles follow and drag carets across visual lines', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: 'a+b+c+d+e+f');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 105,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final lastLine = box.hitMap.lines.last.index;
    final hits = box.hitMap.hitBoxes
        .where(
          (hit) =>
              !hit.ref.isRoot &&
              hit.ref.slotIndex == null &&
              hit.line == lastLine,
        )
        .toList();
    check(lastLine).isGreaterThan(0);
    check(hits.length).isGreaterThan(1);
    await touchDrag(
      tester,
      atomPoint(box, hits.first),
      atomPoint(box, hits.last, after: true),
      longPress: true,
    );
    check(controller.selection.isCollapsed).isFalse;
    check(find.byKey(mathSelectionBaseHandleKey).evaluate()).length.equals(1);
    check(find.byKey(mathSelectionExtentHandleKey).evaluate()).length.equals(1);
    final followers = tester
        .widgetList<CompositedTransformFollower>(
          find.byType(CompositedTransformFollower),
        )
        .toList();
    final baseRect = box.hitMap.caretRect(controller.selection.base);
    final extentRect = box.hitMap.caretRect(controller.selection.extent);
    // Two stems, then two grips, all on their own caret.
    check(followers.length).equals(4);
    for (final (index, rect) in <Rect>[baseRect, extentRect].indexed) {
      check(followers[index].offset.dx).equals(rect.left - 1);
      check(followers[index].offset.dy).isLessOrEqual(rect.top);
      check(followers[index + 2].offset.dy).isGreaterOrEqual(rect.bottom);
    }

    final base = controller.selection.base;
    final firstLineHit = atom(box, (hit) => hit.line == 0);
    final target = atomPoint(box, firstLineHit);
    await dragGripTo(
      tester,
      mathSelectionExtentHandleKey,
      target,
      selection: controller.selection,
    );
    await settleScroll(tester);
    check(controller.selection.base).equals(base);
    check(controller.selection.extent)
        .equals(box.hitMap.resolveTap(box.globalToLocal(target)));
    check(box.hitMap.lineForCaret(controller.selection.extent))
        .isLessThan(lastLine);
  });

  testWidgets('command popover follows a lower-line caret through scrolling', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'a+b+c+d+e+f');
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 110,
        height: 120,
      ),
    );
    await focusField(tester, focus);
    await press(tester, LogicalKeyboardKey.end);
    final box = renderBox(tester);
    check(box.hitMap.lineForCaret(controller.selection.extent))
        .isGreaterThan(0);
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyI);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await settleScroll(tester);

    check(find.byType(CommandPopover).evaluate()).length.equals(1);
    final caret = box.localToGlobal(
      box.hitMap.caretRect(controller.selection.extent).bottomRight,
    );
    final popover = tester.getTopLeft(find.byType(CommandPopover));
    check(popover.dy).isCloseTo(caret.dy + 4, 0.5);
  });

  testWidgets('wrapped IME commits and stays attached across wrap toggles', (
    tester,
  ) async {
    const initial = 'a+b+c+d+e+f';
    final controller = MathEditingController(initialLatex: initial);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 105,
      ),
    );
    await focusField(tester, focus);
    await press(tester, LogicalKeyboardKey.end);
    final original = renderBox(tester);
    check(original.hitMap.lineForCaret(controller.selection.extent))
        .isGreaterThan(0);
    check(tester.testTextInput.hasAnyClients).isTrue;

    Future<void> composeAndCommit(String text) async {
      final before = controller.latex;
      final mirror = tester.testTextInput.editingState!['text']! as String;
      final next = mirror + text;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
          composing: TextRange(start: mirror.length, end: next.length),
        ),
      );
      await tester.pump();
      check(controller.latex).equals(before);
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        ),
      );
      await settleScroll(tester);
      check(controller.latex).equals('$before$text');
    }

    await composeAndCommit('é');
    for (final wrapped in <bool>[false, true]) {
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focus,
          softWrap: wrapped,
          width: 105,
        ),
      );
      await settleScroll(tester);
      check(identical(renderBox(tester), original)).isTrue;
      check(
        identical(
          ControllerHostBinding.of(controller).activeGeometry,
          tester.state<MathFieldState>(find.byType(MathField)),
        ),
      ).isTrue;
      check(tester.testTextInput.hasAnyClients).isTrue;
      await composeAndCommit(wrapped ? 'y' : 'x');
    }
    check(controller.latex).equals('$initial\u00e9xy');
  });

  testWidgets(
    'raw editing on a lower line restores exact selection boundaries',
    (tester) async {
      const source = r'\mathbb{R}';
      final controller = MathEditingController(
        initialLatex: 'a+b+c+$source+d+e',
      );
      final focus = FocusNode();
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focus,
          softWrap: true,
          width: 70,
        ),
      );
      await focusField(tester, focus);
      final box = renderBox(tester);
      final raw = controller.document.root.children
          .whereType<RawLatexNode>()
          .single;
      final hit = box.hitMap.hitBoxes.firstWhere(
        (candidate) => candidate.ref.nodeId == raw.id,
      );
      check(hit.line).isGreaterThan(0);
      final rawIndex = controller.document.root.children.indexWhere(
        (node) => node.id == raw.id,
      );
      final expected = _childSelection(rawIndex);
      final latex = controller.latex;

      await doubleTapAt(tester, box.localToGlobal(hit.rect.center));
      check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;

      await press(tester, LogicalKeyboardKey.escape);
      check(ControllerHostBinding.of(controller).hasTransientEdit).isFalse;
      check(controller.latex).equals(latex);
      check(controller.selection).equals(expected);
    },
  );

  testWidgets('adjacent raw fallback stays on the tapped visual line', (
    tester,
  ) async {
    const firstSource = 'xy';
    const secondSource = r'\mathbb{R}\tag{1}\left(y\right)';
    final controller = MathEditingController();
    final first = RawLatexNode(id: 'raw-first', latex: firstSource);
    final second = RawLatexNode(id: 'raw-second', latex: secondSource);
    controller.value = EditorState(
      document: MathDocument(root: MathSlot(<MathNode>[first, second])),
      selection: MathSelection.collapsed(MathPosition(offset: 0)),
    );
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        width: 60,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final firstHit = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == first.id,
    );
    final secondHit = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == second.id,
    );
    check(firstHit.line).isLessThan(secondHit.line);
    final suffix = Offset(
      box.hitMap.lines[firstHit.line].rect.right - 2,
      firstHit.rect.center.dy,
    );
    check(box.hitMap.hitTest(suffix)).isNull;
    check(box.hitMap.lineForPoint(suffix)).equals(firstHit.line);

    await doubleTapAt(tester, box.localToGlobal(suffix));
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    await press(tester, LogicalKeyboardKey.escape);
    check(controller.selection).equals(_childSelection(0));
    check(controller.selectedLatex).equals(firstSource);

    // Collapse the first raw selection so its touch toolbar cannot cover the
    // lower line before the second real double-tap.
    await press(tester, LogicalKeyboardKey.home);
    final secondStart = Offset(
      box.hitMap.lines[secondHit.line].rect.left + 1,
      secondHit.rect.center.dy,
    );
    await doubleTapAt(tester, box.localToGlobal(secondStart));
    check(ControllerHostBinding.of(controller).hasTransientEdit).isTrue;
    await press(tester, LogicalKeyboardKey.escape);
    check(controller.selection).equals(_childSelection(1));
    check(controller.selectedLatex).equals(secondSource);
  });

  testWidgets('read-only wrapped selection copies without editing', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: 'a+b+c+d');
    final clipboard = InMemoryMathClipboard();
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focus,
        softWrap: true,
        readOnly: true,
        width: 105,
        clipboard: clipboard,
      ),
    );
    await focusField(tester, focus);
    final box = renderBox(tester);
    final first = atom(box, (hit) => hit.position.offset == 0);
    final last = atom(
      box,
      (hit) => hit.position.offset == controller.document.root.length - 1,
    );
    final latex = controller.latex;
    await _mouseDrag(
      tester,
      atomPoint(box, first),
      atomPoint(box, last, after: true),
    );
    check(controller.selectedLatex).equals(latex);
    await press(
      tester,
      LogicalKeyboardKey.keyC,
      modifier: LogicalKeyboardKey.controlLeft,
    );
    check(clipboard.read()).equals(latex);
    await press(tester, LogicalKeyboardKey.backspace);
    check(controller.latex).equals(latex);
  });

  testWidgets('semantics value and selection are unchanged by wrapping', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: 'a+b+c+d');
    await tester.pumpWidget(
      softWrapFieldHost(controller, softWrap: false, width: 110),
    );
    final node = tester.getSemantics(
      find.byKey(const ValueKey<String>('math-field-semantics')),
    );
    final value = node.getSemanticsData().value;
    node.owner!.performAction(
      node.id,
      SemanticsAction.setSelection,
      <String, int>{'base': 0, 'extent': value.length},
    );
    await settleScroll(tester);
    final before = node.getSemanticsData();

    await tester.pumpWidget(
      softWrapFieldHost(controller, softWrap: true, width: 110),
    );
    await settleScroll(tester);
    final after = node.getSemanticsData();
    check(after.value).equals(before.value);
    check(after.textSelection).equals(before.textSelection);
    check(controller.selectedLatex).equals(controller.latex);
    handle.dispose();
  });
}
