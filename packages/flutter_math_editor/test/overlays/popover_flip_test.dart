/// A popover flipped above a field must not cover the
/// formula line.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a flipped popover stays above the field rect', (tester) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: SizedBox(
                height: 40,
                child: MathField(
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
    // A short query gives many suggestions, so the popover is the full 240 px
    // and must flip above the field.
    await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.pump();

    final field = tester.getRect(find.byType(MathField));
    final popover = tester.getRect(find.byType(CommandPopover));
    check(popover.bottom).isLessThan(field.top);
  });
}
