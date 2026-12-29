import 'package:checks/checks.dart';
import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard.dart'
    show MathKeyboard;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show MathKeyboardMetrics;
import 'package:flutter_test/flutter_test.dart';

import 'redesign_support.dart'
    show pumpHostRedesign, pumpRedesign, resetSurface, tab;
import 'support/test_fonts.dart' show loadKeyboardFonts;
import 'support/keyboard_pages.dart' show layoutWithTabs;

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('all four tabs and utilities fit at 360x640 1x', (tester) async {
    await pumpHostRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      brightness: Brightness.light,
    );
    final strip = find.descendant(
      of: find.byType(MathKeyboard),
      matching: find.byWidgetPredicate(
        (w) =>
            w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      ),
    );
    check(strip.evaluate().length, because: 'header has one strip').equals(1);
    final stripRect = tester.getRect(strip.first);
    final labels = <String>['123', 'f(x)', 'abc', 'αβγ'];
    for (final label in labels) {
      final rect = tester.getRect(
        find.descendant(of: strip, matching: find.text(label)),
      );
      // Label must be fully inside the visible strip viewport.
      check(
        rect.left >= stripRect.left - 0.5 &&
            rect.right <= stripRect.right + 0.5,
        because: 'tab "$label" $rect inside strip $stripRect',
      ).isTrue;
    }
    for (final id in <String>['123', 'fx', 'abc', 'greek']) {
      final target = find.byKey(ValueKey<String>('math-tab-$id'));
      final rect = tester.getRect(target);
      check(
        rect.width,
        because: '$id tab tap target width $rect',
      ).isGreaterOrEqual(44);
      check(
        rect.height,
        because: '$id tab tap target height $rect',
      ).isGreaterOrEqual(40);
    }
    for (final key in <String>[
      'math-keyboard-undo',
      'math-keyboard-redo',
      'math-keyboard-dismiss',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey<String>(key)));
      check(
        rect.width,
        because: '$key target width $rect',
      ).isGreaterOrEqual(40);
      check(
        rect.height,
        because: '$key target height $rect',
      ).isGreaterOrEqual(40);
    }
  });

  testWidgets('adjacent tabs have zero gap', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
    );

    final tab0 = tester.getRect(tab('123'));
    final tab1 = tester.getRect(tab('fx'));
    final tab2 = tester.getRect(tab('abc'));
    final tab3 = tester.getRect(tab('greek'));

    check(tab0.right, because: 'tab 0 right == tab 1 left').equals(tab1.left);
    check(tab1.right, because: 'tab 1 right == tab 2 left').equals(tab2.left);
    check(tab2.right, because: 'tab 2 right == tab 3 left').equals(tab3.left);
  });

  testWidgets(
    'indicator rect equals the selected tab rect (after pumpAndSettle)',
    (tester) async {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        layout: layoutWithTabs,
        size: const Size(360, 640),
      );
      await tester.pumpAndSettle();

      final indicatorFinder = find.byKey(
        const ValueKey<String>('math-tab-indicator'),
      );
      expect(indicatorFinder, findsOneWidget);

      // On initial build tab '123' is selected.
      final tab0 = tester.getRect(tab('123'));
      final indicator0 = tester.getRect(indicatorFinder);
      check(indicator0, because: 'indicator equals tab 123 rect').equals(tab0);

      // Tap tab 'fx' and let animation settle.
      await tester.tap(tab('fx'));
      await tester.pumpAndSettle();

      final tab1 = tester.getRect(tab('fx'));
      final indicator1 = tester.getRect(indicatorFinder);
      check(indicator1, because: 'indicator equals tab fx rect').equals(tab1);

      // Tap tab 'greek' and let animation settle.
      await tester.tap(tab('greek'));
      await tester.pumpAndSettle();

      final tab3 = tester.getRect(tab('greek'));
      final indicator3 = tester.getRect(indicatorFinder);
      check(
        indicator3,
        because: 'indicator equals tab greek rect',
      ).equals(tab3);
    },
  );

  testWidgets(
    'indicator moves on tab tap and is mid-way after a partial pump',
    (tester) async {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        layout: layoutWithTabs,
        size: const Size(360, 640),
      );
      await tester.pumpAndSettle();

      final tab0 = tester.getRect(tab('123'));
      final tab1 = tester.getRect(tab('fx'));

      final indicatorFinder = find.byKey(
        const ValueKey<String>('math-tab-indicator'),
      );
      check(tester.getRect(indicatorFinder)).equals(tab0);

      // Tap tab 'fx' to initiate the 250 ms animation.
      await tester.tap(tab('fx'));
      // Pump first frame to start transition.
      await tester.pump();
      // Advance 125 ms (half of 250 ms). Curves.easeInOutCubic is symmetric at t=0.5 -> 0.5.
      await tester.pump(const Duration(milliseconds: 125));

      final midRect = tester.getRect(indicatorFinder);
      final expectedLeft = (tab0.left + tab1.left) / 2;
      final expectedWidth = (tab0.width + tab1.width) / 2;
      check(
        midRect.left > tab0.left && midRect.left < tab1.left,
        because: 'indicator moved between tab 0 and tab 1',
      ).isTrue;
      check(midRect.left, because: 'mid-way left').isCloseTo(expectedLeft, 2.0);
      check(
        midRect.width,
        because: 'mid-way width',
      ).isCloseTo(expectedWidth, 2.0);

      // Complete the animation.
      await tester.pumpAndSettle();
      final settledRect = tester.getRect(indicatorFinder);
      check(settledRect, because: 'settled at tab 1').equals(tab1);
    },
  );

  testWidgets('indicator is instantly equal under disableAnimations', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      disableAnimations: true,
    );
    await tester.pump();

    final indicatorFinder = find.byKey(
      const ValueKey<String>('math-tab-indicator'),
    );
    final tab0 = tester.getRect(tab('123'));
    check(tester.getRect(indicatorFinder)).equals(tab0);

    // Tap tab 'fx' - with animations disabled, a single pump immediately reflects target.
    await tester.tap(tab('fx'));
    await tester.pump();

    final tab1 = tester.getRect(tab('fx'));
    check(tester.getRect(indicatorFinder)).equals(tab1);
  });

  testWidgets('header height is 40*sf*g across width and text scale sweeps', (
    tester,
  ) async {
    for (final (w, h, scale) in <(double, double, double)>[
      (360, 640, 1.0),
      (1024, 768, 1.0),
      (360, 640, 1.5),
      (360, 640, 2.0),
    ]) {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        layout: layoutWithTabs,
        size: Size(w, h),
        textScale: scale,
      );

      final sf = MathKeyboardMetrics.sf(
        keyAreaWidth: w.clamp(0.0, MathKeyboardMetrics.maxWidth),
        viewportHeight: h,
        textScale: scale,
      );
      final g = MathKeyboardMetrics.g(scale);
      final expectedHeight = 40 * sf * g;

      final headerFinder = find.byKey(const Key('math-redesign-header-capped'));
      final actualHeight = tester.getSize(headerFinder).height;
      check(
        actualHeight,
        because: 'header height at ${w}x$h ${scale}x (sf=$sf, g=$g)',
      ).isCloseTo(expectedHeight, 0.01);
    }
  });

  testWidgets('indicator is correct on first build and in RTL', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      textDirection: TextDirection.rtl,
    );

    final indicatorFinder = find.byKey(
      const ValueKey<String>('math-tab-indicator'),
    );
    final tab0 = tester.getRect(tab('123'));
    final indicator = tester.getRect(indicatorFinder);
    check(
      indicator,
      because: 'RTL initial indicator equals tab 123 rect',
    ).equals(tab0);

    // Adjacent tabs have zero gap in RTL too.
    final tab1 = tester.getRect(tab('fx'));
    final tab2 = tester.getRect(tab('abc'));
    final tab3 = tester.getRect(tab('greek'));
    check(
      tab0.left,
      because: 'RTL tab 0 left == tab 1 right',
    ).equals(tab1.right);
    check(
      tab1.left,
      because: 'RTL tab 1 left == tab 2 right',
    ).equals(tab2.right);
    check(
      tab2.left,
      because: 'RTL tab 2 left == tab 3 right',
    ).equals(tab3.right);

    // Tap tab 'fx' in RTL and let it settle.
    await tester.tap(tab('fx'));
    await tester.pumpAndSettle();
    check(
      tester.getRect(indicatorFinder),
      because: 'RTL settled indicator equals tab fx rect',
    ).equals(tab1);
  });

  testWidgets('indicator is correct with text scale 1.5', (tester) async {
    resetSurface(tester);
    await pumpRedesign(
      tester,
      layout: layoutWithTabs,
      size: const Size(360, 640),
      textScale: 1.5,
    );
    await tester.pumpAndSettle();

    final indicatorFinder = find.byKey(
      const ValueKey<String>('math-tab-indicator'),
    );
    final tab0 = tester.getRect(tab('123'));
    check(tester.getRect(indicatorFinder)).equals(tab0);

    await tester.tap(tab('fx'));
    await tester.pumpAndSettle();
    final tab1 = tester.getRect(tab('fx'));
    check(tester.getRect(indicatorFinder)).equals(tab1);
  });
}
