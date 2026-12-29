/// Long-press selection inside `\text{}` must survive
/// small finger jitter during the hold or lift. `LongPressGestureRecognizer`
/// fires `onLongPressMoveUpdate` for any pointer movement after accept with no
/// slop gate, so even a 1–2 px wobble overwrote the node selection with a
/// collapsed `MathSelection(base: _dragBase, extent: _dragBase)`.
library;

import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection, SlotSegment, TextNode;

Widget _field(MathEditingController controller) => MaterialApp(
  home: Scaffold(
    body: Center(child: MathField(controller: controller, autofocus: true)),
  ),
);

RenderMathEditableBox _box(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

Offset _textBodyPoint(WidgetTester tester, MathEditingController controller) {
  final box = _box(tester);
  final text = controller.document.root.children.whereType<TextNode>().single;
  final innerCaret = MathPosition(
    slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
    offset: 2,
  );
  return box.localToGlobal(box.hitMap.caretRect(innerCaret).center);
}

void main() {
  testWidgets(
    'long-press inside \\text{} survives sub-slop jitter on release',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const source = r'\text{hello}';
      final controller = MathEditingController(initialLatex: source);
      await tester.pumpWidget(_field(controller));
      final start = _textBodyPoint(tester, controller);

      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout);
      check(controller.selection).equals(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );

      // Simulate ordinary capacitive lift-off wobble (well below kTouchSlop).
      await gesture.moveTo(start + const Offset(2, 1));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      check(controller.selection.isCollapsed).isFalse;
      check(controller.selection).equals(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      check(controller.selectedLatex).equals(source);
      expect(find.byKey(mathSelectionBaseHandleKey), findsOneWidget);
      expect(find.byKey(mathSelectionExtentHandleKey), findsOneWidget);
    },
  );

  testWidgets(
    'long-press inside \\text{} survives jitter crossing a glyph boundary',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      const source = r'\text{hello}';
      final controller = MathEditingController(initialLatex: source);
      await tester.pumpWidget(_field(controller));
      final start = _textBodyPoint(tester, controller);

      final gesture = await tester.startGesture(start);
      await tester.pump(kLongPressTimeout);
      await gesture.moveTo(start + const Offset(10, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump();

      check(controller.selection).equals(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 1),
        ),
      );
      check(controller.selectedLatex).equals(source);
    },
  );

  testWidgets('long-press on a fraction survives sub-slop jitter on release', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const source = r'\frac{1}{2}+x';
    final controller = MathEditingController(initialLatex: source);
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final start = box.localToGlobal(
      box.hitMap.caretRect(MathPosition(offset: 0)).center + const Offset(8, 0),
    );

    final gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout);
    await gesture.moveTo(start + const Offset(2, 1));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump();

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selectedLatex).equals(r'\frac{1}{2}');
  });

  testWidgets('long-press drag past touch slop still selects a raw range', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = MathEditingController(initialLatex: r'\text{abcdef}');
    await tester.pumpWidget(_field(controller));
    final box = _box(tester);
    final text = controller.document.root.children.whereType<TextNode>().single;
    final startPos = MathPosition(
      slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
      offset: 0,
    );
    final endPos = MathPosition(
      slotPath: <SlotSegment>[SlotSegment(text.id, 0)],
      offset: 5,
    );
    final start = box.localToGlobal(box.hitMap.caretRect(startPos).center);
    final end = box.localToGlobal(box.hitMap.caretRect(endPos).center);

    final gesture = await tester.startGesture(start);
    await tester.pump(kLongPressTimeout);
    await gesture.moveTo(end);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump();

    check(controller.selection.isCollapsed).isFalse;
    check(controller.selection.base.slotPath).isNotEmpty;
    check(controller.selection.extent.slotPath).isNotEmpty;
  });
}
