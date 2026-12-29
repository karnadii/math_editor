import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/widgets/math_field_state.dart'
    show MathFieldState;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A single line long enough to overflow a 220px-wide field.
String _longLatex() => List<String>.generate(48, (_) => 'x').join(' + ');

Widget _app(MathEditingController controller, FocusNode focusNode) =>
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 220,
            child: MathField(
              key: const Key('fr06a-field'),
              controller: controller,
              focusNode: focusNode,
            ),
          ),
        ),
      ),
    );

Future<void> _pumpScroll(WidgetTester tester) async {
  // One frame runs the coalesced post-frame caret-visibility pass; the next
  // settles the scroll position's listeners. (The caret blink ticker keeps
  // pumpAndSettle from ever returning.)
  await tester.pump();
  await tester.pump();
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump();
}

ScrollPosition _viewport(WidgetTester tester) => tester
    .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
    .controller!
    .position;

void main() {
  testWidgets(
    'real key navigation scrolls a narrow field and keeps the caret visible '
    '',
    (tester) async {
      final controller = MathEditingController(initialLatex: _longLatex());
      final focusNode = FocusNode();
      await tester.pumpWidget(_app(controller, focusNode));
      addTearDown(focusNode.dispose);

      // A real tap, not a requestFocus call, focuses the field.
      await tester.tap(find.byKey(const Key('fr06a-field')));
      await tester.pump();
      check(focusNode.hasFocus).isTrue;

      // A real Home key places the caret at the start of the root slot.
      await _press(tester, LogicalKeyboardKey.home);
      check(controller.selection.extent.offset).equals(0);
      check(_viewport(tester).pixels).equals(0.0);

      final state = tester.state<MathFieldState>(find.byType(MathField));
      final box = state.renderBox!;
      final end = controller.document.root.length;

      // Walk the caret to the end with real ArrowRight key events.
      for (var i = 0; i < end; i++) {
        await _press(tester, LogicalKeyboardKey.arrowRight);
      }
      await _pumpScroll(tester);

      check(controller.selection.extent.offset).equals(end);
      final viewport = _viewport(tester);
      check(viewport.pixels > 0).isTrue;
      final caret = box.hitMap.caretRect(controller.selection.extent);
      check(caret.left - viewport.pixels >= 0).isTrue;
      check(caret.right - viewport.pixels <= viewport.viewportDimension).isTrue;

      // Inverse: real Left arrows bring the caret back to the start and the
      // horizontal offset returns to zero.
      for (var i = 0; i < end; i++) {
        await _press(tester, LogicalKeyboardKey.arrowLeft);
      }
      await _pumpScroll(tester);
      check(controller.selection.extent.offset).equals(0);
      check(_viewport(tester).pixels < 1.0).isTrue;
    },
  );
}
