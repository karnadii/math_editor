import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/controller/math_editing_controller.dart'
    show ControllerHostBinding;
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/render/soft_wrap.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;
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
        SlotSegment,
        SymbolKind,
        SymbolNode;

import 'soft_wrap_test_support.dart';

String _breakable() =>
    List<String>.generate(12, (index) => 'x$index').join('+');

MathEditingController _unbreakableOnLowerLine({int prefixCount = 1}) {
  final controller = MathEditingController();
  controller.value = EditorState(
    document: MathDocument(
      root: MathSlot(<MathNode>[
        for (var i = 0; i < prefixCount; i++)
          SymbolNode(
            id: i == 0 ? 'prefix' : 'prefix-$i',
            value: String.fromCharCode(97 + i),
            kind: SymbolKind.variable,
          ),
        RawLatexNode(id: 'wide', latex: 'abcdefghijklmnopqrstuvwxyz'),
      ]),
    ),
    selection: MathSelection.collapsed(MathPosition(offset: prefixCount + 1)),
  );
  return controller;
}

void main() {
  testWidgets('softWrap defaults false and preserves the single-line tree', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    await tester.pumpWidget(softWrapFieldHost(controller, width: 120));
    final box = renderBox(tester);

    check(tester.widget<MathField>(find.byType(MathField)).softWrap).isFalse;
    check(box.softWrap).isFalse;
    check(box.hitMap.lines.length).equals(1);
    check(find.byType(SoftWrapViewportScope).evaluate()).length.equals(0);
    check(scrollable(Axis.vertical).evaluate()).length.equals(0);
    check(scrollable(Axis.horizontal).evaluate()).length.equals(1);
    check(scrollController(tester, Axis.horizontal).position.maxScrollExtent)
        .isGreaterThan(0);
  });

  testWidgets('operator-aware break penalties are host-disableable', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    await tester.pumpWidget(
      softWrapFieldHost(controller, width: 120, softWrap: true),
    );
    check(
      tester.widget<MathField>(find.byType(MathField)).softWrapBreakPenalties,
    ).isTrue;
    check(renderBox(tester).softWrapBreakPenalties).isTrue;

    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        width: 120,
        softWrap: true,
        softWrapBreakPenalties: false,
      ),
    );
    check(
      tester.widget<MathField>(find.byType(MathField)).softWrapBreakPenalties,
    ).isFalse;
    check(renderBox(tester).softWrapBreakPenalties).isFalse;
    check(renderBox(tester).hitMap.lines.length).isGreaterThan(1);
  });

  testWidgets('MathFormField forwards root-only softWrap', (tester) async {
    final controller = MathEditingController(initialLatex: _breakable());
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 140,
              child: MathFormField(controller: controller, softWrap: true),
            ),
          ),
        ),
      ),
    );

    check(tester.widget<MathField>(find.byType(MathField)).softWrap).isTrue;
    check(renderBox(tester).hitMap.lines.length).isGreaterThan(1);
    check(scrollable(Axis.vertical).evaluate()).length.equals(1);
    check(scrollable(Axis.horizontal).evaluate()).length.equals(1);
  });

  testWidgets('changing wrap mode re-lowers an unchanged document', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    final document = controller.document;
    await tester.pumpWidget(softWrapFieldHost(controller, width: 140));
    final box = renderBox(tester);
    final singleLineRoot = box.root;

    await tester.pumpWidget(
      softWrapFieldHost(controller, width: 140, softWrap: true),
    );
    final wrapped = renderBox(tester);
    check(identical(controller.document, document)).isTrue;
    check(identical(wrapped.root, singleLineRoot)).isFalse;
    check(wrapped.softWrap).isTrue;
    check(wrapped.hitMap.lines.length).isGreaterThan(1);

    await tester.pumpWidget(softWrapFieldHost(controller, width: 140));
    final unwrapped = renderBox(tester);
    check(identical(controller.document, document)).isTrue;
    check(identical(unwrapped.root, singleLineRoot)).isFalse;
    check(unwrapped.softWrap).isFalse;
    check(unwrapped.hitMap.lines.length).equals(1);
  });

  testWidgets('in-place wrap toggles keep the live render box operable', (
    tester,
  ) async {
    final controller = MathEditingController(
      initialLatex: r'\frac{a}{b}+' + _breakable(),
    );
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focusNode,
        width: 132,
        height: 80,
      ),
    );
    await focusField(tester, focusNode);
    final original = renderBox(tester);
    final fraction = controller.document.root.children.first as FractionNode;
    final denominator = MathPosition(
      slotPath: <SlotSegment>[SlotSegment(fraction.id, 1)],
      offset: 0,
    );

    void checkLiveBox() {
      final current = renderBox(tester);
      final state = tester.state<MathFieldState>(find.byType(MathField));
      check(identical(current, original)).isTrue;
      check(identical(state.renderBox, current)).isTrue;
      check(
        identical(ControllerHostBinding.of(controller).activeGeometry, state),
      ).isTrue;
      check(current.attached).isTrue;
    }

    Future<void> selectDenominator() async {
      controller.selection = MathSelection.collapsed(denominator);
      await settleScroll(tester);
    }

    Future<void> checkCaretReveal({required bool wrapped}) async {
      controller.selection = MathSelection.collapsed(
        MathPosition(offset: controller.document.root.length),
      );
      await settleScroll(tester);
      final current = renderBox(tester);
      final horizontal = scrollController(tester, Axis.horizontal);
      final caret = current.hitMap.caretRect(controller.selection.extent);
      check(caret.left - horizontal.offset >= -0.5).isTrue;
      check(
        caret.right - horizontal.offset <=
            horizontal.position.viewportDimension + 0.5,
      ).isTrue;
      if (wrapped) {
        final vertical = scrollController(tester, Axis.vertical);
        check(vertical.offset).isGreaterThan(0);
        check(caret.top - vertical.offset >= -0.5).isTrue;
        check(
          caret.bottom - vertical.offset <=
              vertical.position.viewportDimension + 0.5,
        ).isTrue;
      } else {
        check(horizontal.offset).isGreaterThan(0);
      }
      checkLiveBox();
    }

    checkLiveBox();
    for (final wrapped in <bool>[true, false]) {
      await selectDenominator();
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focusNode,
          softWrap: wrapped,
          width: 132,
          height: 80,
        ),
      );
      await settleScroll(tester);
      checkLiveBox();
      await press(tester, LogicalKeyboardKey.arrowUp);
      check(controller.selection.extent.slotPath.last.slotIndex).equals(0);
      await checkCaretReveal(wrapped: wrapped);
    }
  });

  testWidgets(
    'fixed-height wrapped fields scroll vertically, not horizontally',
    (tester) async {
      final controller = MathEditingController(initialLatex: _breakable());
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);
      await tester.pumpWidget(
        softWrapFieldHost(
          controller,
          focusNode: focusNode,
          softWrap: true,
          width: 132,
          height: 92,
        ),
      );
      final box = renderBox(tester);
      final horizontal = scrollController(tester, Axis.horizontal);
      final vertical = scrollController(tester, Axis.vertical);

      check(box.hitMap.lines.length).isGreaterThan(1);
      check(horizontal.position.maxScrollExtent).equals(0);
      check(vertical.position.maxScrollExtent).isGreaterThan(0);
      check(box.viewportWidth).equals(horizontal.position.viewportDimension);
      final scope = tester.widget<SoftWrapViewportScope>(
        find.byType(SoftWrapViewportScope),
      );
      check(scope.viewportWidth).equals(horizontal.position.viewportDimension);

      await focusField(tester, focusNode);
      check(vertical.offset).isGreaterThan(0);
      checkCaretVisible(box, controller, horizontal, vertical);

      await press(tester, LogicalKeyboardKey.home);
      check(vertical.offset).isCloseTo(0, 0.5);
      await press(tester, LogicalKeyboardKey.end);
      check(vertical.offset).isGreaterThan(0);
    },
  );

  testWidgets('unbounded-height wrapped fields grow to their natural height', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    await tester.pumpWidget(
      softWrapFieldHost(controller, softWrap: true, width: 132),
    );
    final box = renderBox(tester);
    final vertical = scrollController(tester, Axis.vertical);
    final fieldSize = tester.getSize(find.byType(MathField));

    check(box.hitMap.lines.length).isGreaterThan(1);
    check(vertical.position.maxScrollExtent).equals(0);
    check(vertical.position.viewportDimension).isCloseTo(box.size.height, 1e-9);
    check(fieldSize.height).isGreaterThan(box.size.height);
    check(scrollController(tester, Axis.horizontal).position.maxScrollExtent)
        .equals(0);
  });

  testWidgets('unbreakable lower-line atoms retain horizontal scrolling', (
    tester,
  ) async {
    final controller = _unbreakableOnLowerLine();
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focusNode,
        softWrap: true,
        width: 120,
        height: 150,
      ),
    );
    final box = renderBox(tester);
    final horizontal = scrollController(tester, Axis.horizontal);
    final vertical = scrollController(tester, Axis.vertical);

    check(box.hitMap.lines.length).equals(2);
    check(box.hitMap.lineForCaret(controller.selection.extent)).equals(1);
    check(horizontal.position.maxScrollExtent).isGreaterThan(0);
    check(box.size.width).isGreaterThan(horizontal.position.viewportDimension);

    await focusField(tester, focusNode);
    check(horizontal.offset).isGreaterThan(0);
    checkCaretVisible(box, controller, horizontal, vertical);

    await press(tester, LogicalKeyboardKey.home);
    final before = controller.selection;
    final center = tester.getCenter(scrollable(Axis.horizontal));
    await touchDrag(tester, center, center - const Offset(40, 0));
    check(horizontal.offset).isGreaterThan(0);
    check(controller.selection).equals(before);
  });

  testWidgets('ordinary touch drag scrolls a wrapped field without selecting', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focusNode,
        softWrap: true,
        width: 132,
        height: 92,
      ),
    );
    await focusField(tester, focusNode);
    await press(tester, LogicalKeyboardKey.home);
    final before = controller.selection;
    final vertical = scrollController(tester, Axis.vertical);
    await touchDrag(
      tester,
      tester.getCenter(scrollable(Axis.vertical)),
      tester.getCenter(scrollable(Axis.vertical)) + const Offset(0, -45),
    );

    check(vertical.offset).isGreaterThan(0);
    check(controller.selection).equals(before);
  });

  testWidgets('two-axis caret reveal uses the text-scaled margin', (
    tester,
  ) async {
    final controller = _unbreakableOnLowerLine(prefixCount: 6);
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focusNode,
        softWrap: true,
        width: 120,
        height: 96,
        textScale: 2,
      ),
    );
    final state = tester.state<MathFieldState>(find.byType(MathField));
    final box = renderBox(tester);
    final horizontal = scrollController(tester, Axis.horizontal);
    final vertical = scrollController(tester, Axis.vertical);

    check(state.scrollMargin).equals(24);
    check(box.hitMap.lines.length).isGreaterThan(1);
    await focusField(tester, focusNode);
    check(horizontal.offset).isGreaterThan(0);
    check(vertical.offset).isGreaterThan(0);
    checkCaretVisible(box, controller, horizontal, vertical);
  });

  testWidgets('one shared controller lays out each field at its own width', (
    tester,
  ) async {
    final controller = MathEditingController(initialLatex: _breakable());
    final narrowFocus = FocusNode();
    final wideFocus = FocusNode();
    addTearDown(narrowFocus.dispose);
    addTearDown(wideFocus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: MathField(
                  controller: controller,
                  focusNode: narrowFocus,
                  softWrap: true,
                  style: const MathFieldStyle(fontSize: 20),
                ),
              ),
              SizedBox(
                width: 280,
                child: MathField(
                  controller: controller,
                  focusNode: wideFocus,
                  softWrap: true,
                  style: const MathFieldStyle(fontSize: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final boxes = tester
        .renderObjectList<RenderMathEditableBox>(
          find.byType(RenderMathEditable),
        )
        .toList();
    check(boxes.length).equals(2);
    check(boxes[0].hitMap.lines.length)
        .isGreaterThan(boxes[1].hitMap.lines.length);
    final horizontal = tester
        .widgetList<SingleChildScrollView>(scrollable(Axis.horizontal))
        .map((widget) => widget.controller!.position.viewportDimension)
        .toList();
    check(boxes[0].viewportWidth).equals(horizontal[0]);
    check(boxes[1].viewportWidth).equals(horizontal[1]);
    check(horizontal[0]).isLessThan(horizontal[1]);

    await focusField(tester, wideFocus);
    check(
      identical(
        ControllerHostBinding.of(controller).activeGeometry,
        tester.state<MathFieldState>(find.byType(MathField).at(1)),
      ),
    ).isTrue;
    await press(tester, LogicalKeyboardKey.arrowUp);
    check(controller.selection.extent.slotPath).length.equals(0);
    await focusField(tester, narrowFocus);
    check(
      identical(
        ControllerHostBinding.of(controller).activeGeometry,
        tester.state<MathFieldState>(find.byType(MathField).at(0)),
      ),
    ).isTrue;
  });

  testWidgets(
    '200% text scale reflows the same root without horizontal overflow',
    (tester) async {
      final controller = MathEditingController(initialLatex: _breakable());
      await tester.pumpWidget(
        softWrapFieldHost(controller, softWrap: true, width: 150, textScale: 1),
      );
      final box = renderBox(tester);
      final root = box.root;
      final linesAt100 = box.hitMap.lines.length;
      final layoutsAt100 = box.debugLayoutCount;

      await tester.pumpWidget(
        softWrapFieldHost(controller, softWrap: true, width: 150, textScale: 2),
      );
      final resized = renderBox(tester);
      check(identical(resized, box)).isTrue;
      check(identical(resized.root, root)).isTrue;
      check(resized.debugLayoutCount).isGreaterThan(layoutsAt100);
      check(resized.style.fontSize).equals(40);
      check(resized.hitMap.lines.length).isGreaterThan(linesAt100);
      check(scrollController(tester, Axis.horizontal).position.maxScrollExtent)
          .equals(0);
      check(tester.state<MathFieldState>(find.byType(MathField)).scrollMargin)
          .equals(24);
    },
  );

  testWidgets('RTL keeps math order and reverses only overflow scrolling', (
    tester,
  ) async {
    final controller = _unbreakableOnLowerLine();
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      softWrapFieldHost(
        controller,
        focusNode: focusNode,
        softWrap: true,
        width: 120,
        height: 150,
        textDirection: TextDirection.rtl,
      ),
    );
    final box = renderBox(tester);
    final first = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == 'prefix',
    );
    final wide = box.hitMap.hitBoxes.firstWhere(
      (hit) => hit.ref.nodeId == 'wide',
    );
    check(first.line).equals(0);
    check(wide.line).equals(1);
    check(box.hitMap.rootLineStarts).deepEquals(<int>[0, 1]);

    final horizontal = scrollController(tester, Axis.horizontal);
    await focusField(tester, focusNode);
    check(horizontal.offset).isCloseTo(0, 0.5);
    await press(tester, LogicalKeyboardKey.home);
    check(horizontal.offset).isGreaterThan(0);

    final ordered = MathEditingController(initialLatex: 'a+b+c');
    await tester.pumpWidget(
      softWrapFieldHost(
        ordered,
        softWrap: true,
        width: 240,
        textDirection: TextDirection.rtl,
      ),
    );
    final orderBox = renderBox(tester);
    final a = orderBox.hitMap.hitBoxes.firstWhere(
      (hit) => hit.position.offset == 0,
    );
    final b = orderBox.hitMap.hitBoxes.firstWhere(
      (hit) => hit.position.offset == 2,
    );
    final c = orderBox.hitMap.hitBoxes.firstWhere(
      (hit) => hit.position.offset == 4,
    );
    check(a.line).equals(b.line);
    check(b.line).equals(c.line);
    check(a.rect.left).isLessThan(b.rect.left);
    check(b.rect.left).isLessThan(c.rect.left);
  });
}
