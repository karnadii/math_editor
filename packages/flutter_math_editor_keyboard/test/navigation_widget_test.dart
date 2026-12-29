/// The ↑/↓ keys on `123` and `f(x)` move the caret through a fraction and a
/// script in a real hosted field.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show FractionNode, MathPosition, MathSelection, ScriptNode, SlotSegment;

import 'support/keyboard_pages.dart';

Future<FocusNode> _pumpHosted(
  WidgetTester tester,
  MathEditingController controller,
) async {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: MathKeyboardViewInsets(
        child: Scaffold(
          body: MathField(
            controller: controller,
            focusNode: focus,
            keyboardType: MathKeyboardType.custom,
          ),
        ),
      ),
    ),
  );
  focus.requestFocus();
  // The hosted keyboard slides in over 250 ms and the caret keeps blinking,
  // so settle on a fixed pump instead of waiting for every frame to stop.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return focus;
}

Future<void> _selectTab(WidgetTester tester, String tabId) async {
  await showPage(tester, tabId, settles: false);
  await tester.pump();
}

Future<void> _tapKey(WidgetTester tester, String keyId) async {
  await tester.tap(find.byKey(ValueKey<String>('math-key-$keyId')));
  await tester.pump();
}

int _lastSlot(MathEditingController controller) =>
    controller.selection.extent.slotPath.last.slotIndex;

void main() {
  for (final tabId in <String>['123', 'fx']) {
    group('$tabId up/down', () {
      testWidgets('moves between fraction numerator and denominator', (
        tester,
      ) async {
        final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
        await _pumpHosted(tester, controller);
        final fraction =
            controller.document.root.children.single as FractionNode;

        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(fraction.id, 0)],
            offset: 0,
          ),
        );
        await tester.pump();
        await _selectTab(tester, tabId);

        check(_lastSlot(controller), because: 'numerator').equals(0);
        await _tapKey(tester, '$tabId.down');
        check(
          _lastSlot(controller),
          because: 'down enters denominator',
        ).equals(1);

        await _tapKey(tester, '$tabId.up');
        check(
          _lastSlot(controller),
          because: 'up returns to numerator',
        ).equals(0);
      });

      testWidgets('moves between superscript and subscript', (tester) async {
        final controller = MathEditingController(initialLatex: 'x_{1}^{2}');
        await _pumpHosted(tester, controller);
        final script = controller.document.root.children.last as ScriptNode;

        controller.selection = MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(script.id, 0)],
            offset: 0,
          ),
        );
        await tester.pump();
        await _selectTab(tester, tabId);

        check(_lastSlot(controller), because: 'superscript').equals(0);
        await _tapKey(tester, '$tabId.down');
        check(
          _lastSlot(controller),
          because: 'down enters subscript',
        ).equals(1);

        await _tapKey(tester, '$tabId.up');
        check(
          _lastSlot(controller),
          because: 'up returns to superscript',
        ).equals(0);
      });
    });
  }
}
