/// Replacing a focused field with another one, as a host does by giving it a
/// new key.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp, Scaffold;

void main() {
  testWidgets('the new field takes the input over with the focus', (
    tester,
  ) async {
    final controller = MathEditingController();
    addTearDown(controller.dispose);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    Widget app(Key fieldKey) => MaterialApp(
      home: Scaffold(
        body: MathField(
          key: fieldKey,
          controller: controller,
          focusNode: focus,
          keyboardType: MathKeyboardType.system,
        ),
      ),
    );
    await tester.pumpWidget(app(const ValueKey<int>(1)));
    focus.requestFocus();
    await tester.pump();
    check(tester.testTextInput.hasAnyClients).isTrue;

    await tester.pumpWidget(app(const ValueKey<int>(2)));
    await tester.pump();
    check(focus.hasFocus).isTrue;
    check(tester.testTextInput.hasAnyClients).isTrue;
    check(tester.testTextInput.isVisible).isTrue;

    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await tester.pump();
    check(controller.latex).equals('7');
  });
}
