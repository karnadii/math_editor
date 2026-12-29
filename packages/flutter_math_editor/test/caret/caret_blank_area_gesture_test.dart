import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kLongPressTimeout, kSecondaryButton, kTouchSlop;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart'
    show MathEditingController;
import 'package:flutter_math_editor/src/render/render_math_editable.dart'
    show RenderMathEditableBox;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import 'caret_test_helpers.dart';

/// Row through the middle of the first atom of `abcdef`.
double _rowY(RenderMathEditableBox box) =>
    box.hitMap.hitBoxes.first.rect.center.dy;

/// Global point on that row at local [dx].
Offset _rowPoint(RenderMathEditableBox box, double dx) =>
    box.localToGlobal(Offset(dx, _rowY(box)));

/// A point [dx] logical pixels past the formula's painted right edge.
Offset _pastEnd(RenderMathEditableBox box, double dx) =>
    _rowPoint(box, box.size.width + dx);

/// Starts a drag inside `a` and crosses the recognizer's slop while still in
/// `a`, so the pan's base resolves to offset 1 (after `a`).
Future<(TestGesture, Offset)> _startDrag(
  WidgetTester tester,
  RenderMathEditableBox box, {
  required PointerDeviceKind kind,
  int pointer = 1,
  bool longPress = false,
}) async {
  final caret1X = box.hitMap.caretRect(MathPosition(offset: 1)).center.dx;
  // Touch selection starts at the long-press point, so begin exactly after
  // `a`. Mouse selection can begin inside the atom and still resolve there.
  final startX = kind == PointerDeviceKind.touch ? caret1X : caret1X - 5.75;
  final crossX = caret1X;
  final gesture = await tester.startGesture(
    _rowPoint(box, startX),
    pointer: pointer,
    kind: kind,
  );
  if (longPress) await tester.pump(kLongPressTimeout);
  final crossing = _rowPoint(box, crossX);
  await gesture.moveTo(crossing);
  await tester.pump();
  return (gesture, crossing);
}

/// Continues [gesture] from [from] to [to] in eight pointer moves.
Future<void> _dragTo(
  WidgetTester tester,
  TestGesture gesture,
  Offset from,
  Offset to,
) async {
  for (var step = 1; step <= 8; step++) {
    await gesture.moveTo(Offset.lerp(from, to, step / 8)!);
    await tester.pump();
  }
}

/// Asserts the 1..6 selection produced by dragging across `abcdef`.
void _checkDragSelection(MathEditingController controller) {
  final selection = controller.selection;
  check(selection.isCollapsed, because: '$selection').isFalse;
  check(selection.base.offset, because: '$selection').equals(1);
  check(selection.extent.offset, because: '$selection').equals(6);
}

void main() {
  testWidgets('a mouse drag released past the end keeps its selection', (
    tester,
  ) async {
    final (c, box) = await pumpCaretField(tester, latex: 'abcdef');
    final (gesture, crossing) = await _startDrag(
      tester,
      box,
      kind: PointerDeviceKind.mouse,
    );
    final end = _pastEnd(box, 40);
    await _dragTo(tester, gesture, crossing, end);
    _checkDragSelection(c);
    await gesture.up();
    await tester.pump();
    _checkDragSelection(c);
  });

  testWidgets('a touch long-press drag released in the padding keeps its '
      'selection', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // A larger font gives the touch slop (18 px) room inside the first atom,
    // so the slop-crossing move still resolves to the caret after `a`.
    final (c, box) = await pumpCaretField(
      tester,
      latex: 'abcdef',
      fontSize: 44,
    );
    final (gesture, crossing) = await _startDrag(
      tester,
      box,
      kind: PointerDeviceKind.touch,
      longPress: true,
    );
    final end = _pastEnd(box, 40);
    await _dragTo(tester, gesture, crossing, end);
    _checkDragSelection(c);
    await gesture.up();
    await tester.pump();
    _checkDragSelection(c);
  });

  testWidgets('a plain tap in the blank area still places the caret at the '
      'end', (tester) async {
    final (c, box) = await pumpCaretField(tester, latex: 'abcdef');
    c.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    await tester.tapAt(_pastEnd(box, 40));
    await tester.pump();
    check(
      c.selection.extent,
      because: '${c.selection}',
    ).equals(MathPosition(offset: 6));
  });

  testWidgets('a secondary click in the padding does not move the caret', (
    tester,
  ) async {
    final (c, box) = await pumpCaretField(tester, latex: 'abcdef');
    c.selection = MathSelection.collapsed(MathPosition(offset: 2));
    await tester.pump();
    final gesture = await tester.startGesture(
      _pastEnd(box, 20),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await gesture.up();
    await tester.pump();
    check(
      c.selection.extent,
      because: '${c.selection}',
    ).equals(MathPosition(offset: 2));
  });

  testWidgets('a swipe started in the padding does not move the caret', (
    tester,
  ) async {
    final (c, box) = await pumpCaretField(tester, latex: 'abcdef');
    c.selection = MathSelection.collapsed(MathPosition(offset: 0));
    await tester.pump();
    final start = _pastEnd(box, 2);
    final end = _pastEnd(box, kTouchSlop + 22);
    final gesture = await tester.startGesture(
      start,
      kind: PointerDeviceKind.mouse,
    );
    await _dragTo(tester, gesture, start, end);
    await gesture.up();
    await tester.pump();
    check(
      c.selection.extent,
      because: '${c.selection}',
    ).equals(MathPosition(offset: 0));
  });

  testWidgets('simultaneous pointers are tracked independently', (
    tester,
  ) async {
    final (c, box) = await pumpCaretField(tester, latex: 'abcdef');
    // Pointer 1 drags inside the formula and overshoots the end.
    final (drag, crossing) = await _startDrag(
      tester,
      box,
      kind: PointerDeviceKind.mouse,
    );
    final end = _pastEnd(box, 40);
    final halfway = _pastEnd(box, 12);
    await _dragTo(tester, drag, crossing, halfway);
    _checkDragSelection(c);

    // Pointer 2 taps the padding while pointer 1 is still dragging.
    final tap = await tester.startGesture(
      _pastEnd(box, 20),
      pointer: 2,
      kind: PointerDeviceKind.mouse,
    );
    await tap.up();
    await tester.pump();

    // Finishing pointer 1 must not collapse the selection it dragged.
    await _dragTo(tester, drag, halfway, end);
    await drag.up();
    await tester.pump();
    _checkDragSelection(c);
  });
}
