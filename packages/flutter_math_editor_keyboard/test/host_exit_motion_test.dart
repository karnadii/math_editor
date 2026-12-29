import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'host_support.dart';

Future<void> _settleShown(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 25));
  }
}

void main() {
  testWidgets('inset shrinks monotonically to 0 over 200 ms while the '
      'keyboard stays mounted', (tester) async {
    final host = HostHarness(tester);
    await host.pumpHost();
    await host.show();
    await _settleShown(tester);
    final h = tester.getSize(find.byType(MathKeyboard)).height;
    check((host.inset - h).abs() < 0.5).isTrue;

    host.focus.unfocus();
    await tester.pump();
    // No jump on the first hide frame.
    check((host.inset - h).abs() < 0.5).isTrue;

    final samples = <double>[];
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      samples.add(host.inset);
      expect(find.byType(MathKeyboard), findsOneWidget);
    }
    for (var i = 1; i < samples.length; i++) {
      check(samples[i] <= samples[i - 1]).isTrue;
      check(samples[i] >= 0).isTrue;
    }

    // The exit is still running at 175 ms; it finishes at 200 ms and only
    // then is the keyboard removed.
    expect(find.byType(MathKeyboard), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 25));
    check(host.inset).equals(0.0);
    expect(find.byType(MathKeyboard), findsNothing);
  });

  testWidgets('showing again during exit reverses from the current value', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost();
    await host.show();
    await _settleShown(tester);
    final h = tester.getSize(find.byType(MathKeyboard)).height;

    host.focus.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final midExit = host.inset;
    check(midExit > 0).isTrue;
    check(midExit < h).isTrue;

    host.focus.requestFocus();
    await tester.pump();
    // No jump back to zero or straight to H: the reversal continues here.
    check((host.inset - midExit).abs() < 0.5).isTrue;
    expect(find.byType(MathKeyboard), findsOneWidget);

    await _settleShown(tester);
    check((host.inset - h).abs() < 0.5).isTrue;
  });
}
