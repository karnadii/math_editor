import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  testWidgets('long line ending in x^2: caret at end stays scrolled right', (
    tester,
  ) async {
    final latex = '${List<String>.generate(30, (_) => 'x').join('+')}+x^2';
    final controller = MathEditingController(initialLatex: latex);
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 200,
              child: MathField(controller: controller, focusNode: focus),
            ),
          ),
        ),
      ),
    );
    focus.requestFocus();
    await tester.pump();
    controller.selection = MathSelection.collapsed(
      MathPosition(offset: controller.document.root.length - 2),
    );
    await tester.pump();
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      await tester.pump();
    }
    final position = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!
        .position;
    check(controller.selection.extent)
        .equals(MathPosition(offset: controller.document.root.length));
    check(
      position.pixels,
      because: 'viewport jumped back to the start',
    ).isGreaterThan(position.maxScrollExtent - 5);
  });
}
