import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show InputDecoration, MaterialApp, Scaffold;

const fieldKey = Key('soft-wrap-field');

/// A deterministic field host with optional bounded height and text scaling.
Widget softWrapFieldHost(
  MathEditingController controller, {
  FocusNode? focusNode,
  bool softWrap = false,
  bool softWrapBreakPenalties = true,
  bool readOnly = false,
  double width = 180,
  double? height,
  double textScale = 1,
  TextDirection textDirection = TextDirection.ltr,
  MathClipboard? clipboard,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Directionality(
      textDirection: textDirection,
      child: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            height: height,
            child: MathField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              softWrap: softWrap,
              softWrapBreakPenalties: softWrapBreakPenalties,
              readOnly: readOnly,
              clipboard: clipboard,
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

Finder scrollable(Axis axis) => find.byWidgetPredicate(
  (widget) => widget is SingleChildScrollView && widget.scrollDirection == axis,
);

ScrollController scrollController(WidgetTester tester, Axis axis) =>
    tester.widget<SingleChildScrollView>(scrollable(axis)).controller!;

RenderMathEditableBox renderBox(WidgetTester tester) =>
    tester.renderObject<RenderMathEditableBox>(find.byType(RenderMathEditable));

/// Two frames run the coalesced post-frame caret scroll without waiting for the
/// repeating caret-blink ticker.
Future<void> settleScroll(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

Future<void> focusField(WidgetTester tester, FocusNode node) async {
  node.requestFocus();
  await settleScroll(tester);
}

Future<void> press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  LogicalKeyboardKey? modifier,
}) async {
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyEvent(key);
  if (modifier != null) await tester.sendKeyUpEvent(modifier);
  await settleScroll(tester);
}

HitBox atom(RenderMathEditableBox box, bool Function(HitBox hit) where) =>
    box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null && where(hit),
    );

Offset atomPoint(RenderMathEditableBox box, HitBox hit, {bool after = false}) =>
    box.localToGlobal(
      Offset(
        after ? hit.rect.right - 1 : hit.rect.left + 1,
        hit.rect.center.dy,
      ),
    );

Future<void> doubleTapAt(WidgetTester tester, Offset point) async {
  await tester.tapAt(point);
  await tester.pump();
  await tester.tapAt(point);
  await tester.pump();
  await tester.pump();
}

Future<void> touchDrag(
  WidgetTester tester,
  Offset start,
  Offset end, {
  bool longPress = false,
}) async {
  final gesture = await tester.startGesture(start);
  if (longPress) await tester.pump(const Duration(milliseconds: 600));
  final delta = end - start;
  for (var step = 1; step <= 8; step++) {
    await gesture.moveTo(start + delta * (step / 8));
    await tester.pump();
  }
  await gesture.up();
  await settleScroll(tester);
}

/// Asserts that a local caret rect is inside the viewport after scrolling.
void checkCaretVisible(
  RenderMathEditableBox box,
  MathEditingController controller,
  ScrollController horizontal,
  ScrollController vertical,
) {
  final rect = box.hitMap.caretRect(controller.selection.extent);
  check(rect.left - horizontal.offset >= -0.5).isTrue;
  check(
    rect.right - horizontal.offset <=
        horizontal.position.viewportDimension + 0.5,
  ).isTrue;
  check(rect.top - vertical.offset >= -0.5).isTrue;
  check(
    rect.bottom - vertical.offset <= vertical.position.viewportDimension + 0.5,
  ).isTrue;
}
