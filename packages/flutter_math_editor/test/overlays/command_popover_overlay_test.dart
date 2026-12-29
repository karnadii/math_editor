import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_math_editor/editor_internals.dart' show CommandPopover;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester,
  MathEditingController controller, {
  ValueChanged<int>? onOutsideTap,
}) async {
  final focus = FocusNode();
  var taps = 0;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: <Widget>[
            SizedBox(
              height: 40,
              child: MathField(
                controller: controller,
                focusNode: focus,
                keyboardType: MathKeyboardType.system,
              ),
            ),
            ElevatedButton(
              onPressed: () {
                taps++;
                onOutsideTap?.call(taps);
              },
              child: const Text('outside'),
            ),
          ],
        ),
      ),
    ),
  );
  focus.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.backslash);
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
  await tester.pump();
}

void main() {
  testWidgets('a button below the field still receives taps', (tester) async {
    final controller = MathEditingController();
    var taps = 0;
    // Build the counting button into the original tree. Re-pumping
    // with a fresh FocusNode closes the popover and makes the test vacuous.
    await _pump(tester, controller, onOutsideTap: (count) => taps = count);
    expect(find.byType(CommandPopover), findsOneWidget);
    final popoverRect = tester.getRect(find.byType(CommandPopover));

    await tester.tap(find.text('outside'));
    await tester.pump();

    check(taps).equals(1);
    // The popover was on screen at the moment of the tap; the button's centre
    // was outside it, so the tap really passed through rather than hitting a
    // re-pumped tree with no popover at all.
    final buttonCenter = tester.getCenter(find.text('outside'));
    check(popoverRect.contains(buttonCenter)).isFalse;
  });

  testWidgets('the popover stays within the screen', (tester) async {
    final controller = MathEditingController();
    await _pump(tester, controller);
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    final rect = tester.getRect(find.byType(CommandPopover));
    check(rect.left >= 0).isTrue;
    check(rect.top >= 0).isTrue;
    check(rect.right <= screen.width + 1).isTrue;
    check(rect.bottom <= screen.height + 1).isTrue;
  });
}
