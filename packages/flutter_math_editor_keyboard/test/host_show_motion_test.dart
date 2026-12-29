import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'host_support.dart';

void main() {
  testWidgets('inset grows monotonically from 0 to H over 250 ms', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost();
    check(host.inset).equals(0.0);

    host.focus.requestFocus();
    await tester.pump();
    // The keyboard is mounted but not measured yet: no full-height jump.
    expect(find.byType(MathKeyboard), findsOneWidget);
    check(host.inset).equals(0.0);
    await tester.pump();
    check(host.inset).equals(0.0);

    final samples = <double>[];
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      samples.add(host.inset);
    }

    final h = tester.getSize(find.byType(MathKeyboard)).height;
    check(h > 0).isTrue;
    check(samples.first > 0).isTrue;
    for (var i = 1; i < samples.length; i++) {
      check(samples[i] >= samples[i - 1]).isTrue;
      check(samples[i] <= h + 0.5).isTrue;
    }
    // Exactly H when the 250 ms slide completes (never short, never over).
    check((samples.last - h).abs() < 0.5).isTrue;
    await tester.pump(const Duration(milliseconds: 25));
    check((host.inset - h).abs() < 0.5).isTrue;
  });

  testWidgets('disableAnimations reports H after one pump and 0 after one '
      'pump on hide', (tester) async {
    final host = HostHarness(tester);
    await host.pumpHost(disableAnimations: true);
    // Two frames mount and measure the keyboard; the animation itself has a
    // zero duration, so there is no intermediate inset to sample.
    await host.show();
    final h = tester.getSize(find.byType(MathKeyboard)).height;
    check((host.inset - h).abs() < 0.5).isTrue;

    host.focus.unfocus();
    await tester.pump();
    check(host.inset).equals(0.0);
    expect(find.byType(MathKeyboard), findsNothing);

    // Re-show in a single frame without waiting for a fresh measurement.
    host.focus.requestFocus();
    await tester.pump();
    check((host.inset - h).abs() < 0.5).isTrue;
    expect(find.byType(MathKeyboard), findsOneWidget);
  });
}
