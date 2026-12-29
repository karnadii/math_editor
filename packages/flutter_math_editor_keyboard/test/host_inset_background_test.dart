import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'host_support.dart';

const Key _stripKey = ValueKey<String>('math-keyboard-bottom-inset-background');

Future<double> _settledKeyBottom(
  WidgetTester tester,
  double bottomPadding,
) async {
  final host = HostHarness(tester);
  await host.pumpHost(bottomPadding: bottomPadding);
  await host.show();
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 25));
  }
  final bottom = host.keyboardBottom.dy;
  host.focus.unfocus();
  await tester.pump();
  return bottom;
}

void main() {
  testWidgets('background strip shares the keyboard slide without overlap', (
    tester,
  ) async {
    final host = HostHarness(tester);
    await host.pumpHost(bottomPadding: 34);
    await host.show();
    final strip = find.byKey(_stripKey);

    void checkAttached(String phase) {
      check(
        (tester.getRect(strip).top - host.keyboardBottom.dy).abs(),
        because: '$phase: strip top stays attached to the keyboard bottom',
      ).isLessThan(0.5);
    }

    checkAttached('show start');
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      checkAttached('show ${(i + 1) * 25} ms');
    }

    await host.hide();
    checkAttached('hide start');
    for (var i = 0; i < 7; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      checkAttached('hide ${(i + 1) * 25} ms');
    }
  });

  testWidgets('background paints under padding.bottom while the keys stay '
      'above it', (tester) async {
    final bottom0 = await _settledKeyBottom(tester, 0);
    final bottom34 = await _settledKeyBottom(tester, 34);

    // The keys move up by exactly the home-indicator strip.
    check((bottom0 - bottom34 - 34).abs() < 0.5).isTrue;

    final host = HostHarness(tester);
    await host.pumpHost(bottomPadding: 34);
    await host.show();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }

    final strip = find.byKey(_stripKey);
    expect(strip, findsOneWidget);
    final stripRect = tester.getRect(strip);
    check((stripRect.height - 34).abs() < 0.5).isTrue;
    final screenBottom = MediaQuery.of(host.childContext!).size.height;
    check((stripRect.bottom - screenBottom).abs() < 0.5).isTrue;

    // The strip uses the keyboard's own background role colour.
    final stripColor = tester
        .widget<ColoredBox>(
          find.descendant(of: strip, matching: find.byType(ColoredBox)),
        )
        .color;
    final root = find.byKey(const ValueKey<String>('math-redesign-root'));
    final decoration = tester.widget<DecoratedBox>(root).decoration;
    check(decoration is BoxDecoration).isTrue;
    check((decoration as BoxDecoration).color).equals(stripColor);

    // The strip is excluded from the inset, so the body maths is unchanged.
    final keyboardHeight = tester.getSize(find.byType(MathKeyboard)).height;
    check((host.inset - keyboardHeight).abs() < 0.5).isTrue;
  });
}
