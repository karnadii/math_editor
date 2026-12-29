/// The command popover is anchored to the caret through `OverlayPortal`,
/// is tappable, and is not clipped by the field's edges.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/src/editing/command_mode.dart';
import 'package:math_editor_core/math_editor_core.dart' show FunctionNode;

Future<void> _pumpClippedField(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 120,
            height: 40,
            child: ClipRect(
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.system,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
}

void main() {
  testWidgets('the popover lives in the overlay, follows the caret and is '
      'tappable beyond the field edge', (tester) async {
    final controller = MathEditingController();
    await _pumpClippedField(tester, controller);

    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();

    expect(find.byType(CommandPopover), findsOneWidget);
    // An OverlayPortal child is a descendant of the root Overlay, not of the
    // clipping SizedBox, and is not swallowed by an IgnorePointer.
    expect(
      find.ancestor(
        of: find.byType(CommandPopover),
        matching: find.byType(Overlay),
      ),
      findsWidgets,
    );
    expect(
      find.ancestor(
        of: find.byType(CommandPopover),
        matching: find.byWidgetPredicate(
          (widget) => widget is IgnorePointer && widget.ignoring,
        ),
      ),
      findsNothing,
    );

    final fieldRect = tester.getRect(find.byType(MathField));
    final popoverRect = tester.getRect(find.byType(CommandPopover));
    check(popoverRect.bottom > fieldRect.bottom).isTrue;

    // A real tap well below the clipped field still reaches the suggestion.
    await tester.tap(find.text(r'\sin'));
    await tester.pump();

    check(findCommandBuffer(controller.value)).isNull;
    final node = controller.document.root.children.single;
    check(node is FunctionNode && node.name == 'sin').isTrue;
  });
}
