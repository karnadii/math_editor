import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'host_support.dart';

const Key _dismissKey = ValueKey<String>('math-keyboard-dismiss');

void main() {
  testWidgets('hosted dismiss unfocuses the field and runs the exit', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost();
    await host.show();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    final h = tester.getSize(find.byType(MathKeyboard)).height;
    check(host.focus.hasFocus).isTrue;
    expect(find.byKey(_dismissKey), findsOneWidget);

    await tester.tap(find.byKey(_dismissKey));
    await tester.pump();
    check(host.focus.hasFocus).isFalse;

    await tester.pump(const Duration(milliseconds: 100));
    check(host.inset < h).isTrue;
    expect(find.byType(MathKeyboard), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 100));
    check(host.inset).equals(0.0);
    expect(find.byType(MathKeyboard), findsNothing);
  });

  testWidgets('parameters are forwarded to the hosted MathKeyboard', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost(
      showUndoRedo: false,
      showDismissButton: false,
      preferences: const MathKeyboardPreferences(enableHapticFeedback: true),
    );
    await host.show();

    final keyboard = tester.widget<MathKeyboard>(find.byType(MathKeyboard));
    check(keyboard.showUndoRedo).isFalse;
    check(keyboard.showDismissButton).equals(false);
    check(keyboard.preferences.enableHapticFeedback).equals(true);
    expect(find.byKey(_dismissKey), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('math-keyboard-undo')),
      findsNothing,
    );

    // Defaults are additive: undo/redo and dismiss are on, haptics follow the
    // platform when the host leaves the knob null.
    host.focus.unfocus();
    await tester.pump();
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    await host.pumpHost();
    await host.show();
    final defaultKeyboard = tester.widget<MathKeyboard>(
      find.byType(MathKeyboard),
    );
    check(defaultKeyboard.showUndoRedo).isTrue;
    check(defaultKeyboard.showDismissButton).equals(true);
    check(defaultKeyboard.preferences.enableHapticFeedback).equals(null);
    expect(find.byKey(_dismissKey), findsOneWidget);
  });
}
