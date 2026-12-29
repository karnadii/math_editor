import 'package:checks/checks.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show Container, Key;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/src/overlays/selection_overlay.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'caret_test_helpers.dart';

void main() {
  testWidgets('the command popover anchors at the corrected after-structure '
      'caret', (tester) async {
    final (controller, box) = await pumpCaretField(tester, latex: r'x^2');
    controller.selection = MathSelection.collapsed(
      MathPosition(offset: controller.document.root.length),
    );
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();
    await tester.pump();

    // Command mode inserts a buffer at the caret; the popover anchors to the
    // live caret, which is still beyond the trailing structure.
    final expectedX = box.localToGlobal(
      box.hitMap.caretRect(controller.selection.extent).bottomRight,
    );
    expect(find.byType(CommandPopover), findsOneWidget);
    final popover = tester.getRect(find.byType(CommandPopover));
    // The popover is anchored to the caret plus a 4px gap; a loose tolerance
    // absorbs command-mode buffer relayout while still distinguishing the old
    // x=0 fallback (which pinned the popover to the field's left edge).
    check(
      popover.left,
      because: 'caret x=${expectedX.dx}, popover=$popover',
    ).isCloseTo(expectedX.dx + 4, 12.0);
  });

  testWidgets('touch selection handles use the corrected end caret', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final (controller, box) = await pumpCaretField(
      tester,
      latex: r'\frac{1}{2}',
    );
    final end = MathPosition(offset: controller.document.root.length);
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: end,
    );
    await tester.pump();
    await tester.pump();

    final expected = box.localToGlobal(box.hitMap.caretRect(end).topLeft);
    Offset dot(Key grip) => tester.getCenter(
      find.descendant(of: find.byKey(grip), matching: find.byType(Container)),
    );
    final base = dot(mathSelectionBaseHandleKey);
    final extent = dot(mathSelectionExtentHandleKey);
    check(base.dx, because: 'base=$base').isCloseTo(
      box
          .localToGlobal(box.hitMap.caretRect(MathPosition(offset: 0)).topLeft)
          .dx,
      1.0,
    );
    check(
      extent.dx,
      because: 'extent=$extent expected x=${expected.dx}',
    ).isCloseTo(expected.dx, 1.0);
    check(
      extent.dx - base.dx,
      because: 'base=$base extent=$extent',
    ).isGreaterThan(3);
  });
}
