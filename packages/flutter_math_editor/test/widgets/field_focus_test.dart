/// A tap anywhere in the decorated field focuses it,
/// including its padding and corners, empty or non-empty.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester,
  FocusNode focus,
  MathEditingController controller,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 800,
            height: 48,
            child: MathField(
              controller: controller,
              focusNode: focus,
              keyboardType: MathKeyboardType.none,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  for (final initial in <String>['', 'x']) {
    testWidgets('corners focus ${initial.isEmpty ? 'empty' : 'full'} '
        'field', (tester) async {
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final controller = MathEditingController(initialLatex: initial);
      addTearDown(controller.dispose);
      await _pump(tester, focus, controller);

      final rect = tester.getRect(find.byType(MathField));
      check(focus.hasFocus).isFalse;

      await tester.tapAt(rect.topLeft + const Offset(4, 4));
      await tester.pump();
      check(focus.hasFocus).isTrue;

      focus.unfocus();
      await tester.pump();
      await tester.tapAt(rect.topRight + const Offset(-4, 4));
      await tester.pump();
      check(focus.hasFocus).isTrue;

      focus.unfocus();
      await tester.pump();
      await tester.tapAt(rect.bottomLeft + const Offset(4, -4));
      await tester.pump();
      check(focus.hasFocus).isTrue;
    });
  }
}
