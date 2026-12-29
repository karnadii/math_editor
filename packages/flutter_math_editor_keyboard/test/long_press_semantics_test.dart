/// A math key without alternates must not advertise a no-op long-press
/// action to assistive technology.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('only keys with alternates expose a long-press action', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MathKeyboard(controller: controller)),
        ),
      );
      await tester.pump();

      final digit = tester.getSemantics(find.bySemanticsLabel('7').first);
      check(digit.getSemanticsData().hasAction(SemanticsAction.longPress))
          .isFalse;

      final paren = tester.getSemantics(
        find.bySemanticsLabel('Left parenthesis').first,
      );
      check(paren.getSemanticsData().hasAction(SemanticsAction.longPress))
          .isTrue;
    } finally {
      handle.dispose();
    }
  });
}
