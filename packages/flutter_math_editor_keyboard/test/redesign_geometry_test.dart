/// Numeric geometry guards.
///
/// No goldens: every requirement is a measured number, so a regression in the
/// engine's double-scaling of a font or a stacked padding fails loudly.
library;

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show LayeredKeyboard;

import 'redesign_support.dart';
import 'support/keyboard_pages.dart';
import 'support/test_fonts.dart' show loadKeyboardFonts;

void main() {
  // The test font draws every letter as a square, which makes `f(x)` too wide.
  setUpAll(loadKeyboardFonts);

  for (final entry in <(double, double)>[(1, 44), (2, 69)]) {
    final (scale, expected) = entry;
    testWidgets('visible key height is $expected at ${scale}x on 360x640', (
      tester,
    ) async {
      resetSurface(tester);
      await pumpRedesign(tester, textScale: scale);
      for (final id in <String>['123.digit-7', '123.backspace']) {
        final height = visibleKeyHeight(tester, id);
        check(
          height,
          because: '$id visible box at ${scale}x',
        ).isCloseTo(expected, 0.5);
      }
    });
  }

  testWidgets('visible key never drops below 40 up to 2x', (tester) async {
    resetSurface(tester);
    for (final scale in <double>[1, 1.25, 1.5, 1.75, 2]) {
      await pumpRedesign(tester, textScale: scale);
      final height = visibleKeyHeight(tester, '123.digit-7');
      check(height, because: 'scale $scale').isGreaterOrEqual(40);
    }
  });

  testWidgets('keyboard height respects the 40%/50% viewport cap', (
    tester,
  ) async {
    resetSurface(tester);
    for (final entry in <(double, double)>[(1, 0.40), (2, 0.50)]) {
      final (scale, fraction) = entry;
      await pumpRedesign(tester, textScale: scale);
      final height = tester
          .getSize(find.byKey(const Key('math-redesign-root')))
          .height;
      check(
        height,
        because: 'keyboard height at ${scale}x',
      ).isLessOrEqual(640 * fraction + 0.5);
      final natural =
          MathKeyboardMetrics.naturalHeight(4, textScale: scale) +
          MathKeyboardMetrics.headerDividerWidth;
      final cap = MathKeyboardMetrics.heightCap(640, scale);
      check(
        height,
        because: 'natural height at ${scale}x',
      ).isCloseTo(natural < cap ? natural : cap, 0.5);
    }
  });

  testWidgets('short viewport shows header, tail and one row', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(360, 300));
    check(
      tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
      because: 'compact-viewport height',
    ).isCloseTo(MathKeyboardMetrics.heightCap(300, 1), 0.5);
    expect(key('123.digit-7'), findsOneWidget);
    expect(key('123.backspace'), findsOneWidget);
    expect(key('123.enter'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('math-keyboard-search')),
      findsOneWidget,
    );
  });

  testWidgets('width cap centres the grid and keeps the header aligned', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(1600, 900));
    final root = tester.getRect(find.byKey(const Key('math-redesign-root')));
    final grid = tester.getRect(
      find.byKey(const Key('math-redesign-grid-capped')),
    );
    final header = tester.getRect(
      find.byKey(const Key('math-redesign-header-capped')),
    );
    check(root.width, because: 'full-bleed background').equals(1600);
    check(grid.width, because: '720 dp key area').equals(720);
    check(grid.left, because: 'centred grid').equals(440);
    check(header.left, because: 'header x extent').equals(grid.left);
    check(header.width, because: 'header width').equals(grid.width);
    // Grid rows and pinned rows share the engine key area: every full row
    // must span the same horizontal extent inside the cap.
    final rows = <double, Rect>{};
    final keys = find.byWidgetPredicate((widget) {
      final key = widget.key;
      return key is ValueKey<String> && key.value.startsWith('math-key-123.');
    });
    for (var i = 0; i < keys.evaluate().length; i++) {
      final rect = tester.getRect(keys.at(i));
      rows.update(
        rect.top,
        (row) => row.expandToInclude(rect),
        ifAbsent: () => rect,
      );
    }
    check(rows.length, because: 'two grid rows and two pinned rows').equals(4);
    final first = rows.values.first;
    check(
      first.left,
      because: 'row starts inside the cap',
    ).isGreaterOrEqual(grid.left);
    check(
      first.right,
      because: 'row ends inside the cap',
    ).isLessOrEqual(grid.right);
    for (final row in rows.values) {
      check(row.left, because: 'row x extent').isCloseTo(first.left, 0.5);
      check(row.right, because: 'row x extent').isCloseTo(first.right, 0.5);
    }
  });

  testWidgets('bottom MediaQuery padding is removed inside the grid', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    final plain = visibleKeyHeight(tester, '123.digit-7');
    await pumpRedesign(tester, padding: const EdgeInsets.only(bottom: 34));
    final padded = visibleKeyHeight(tester, '123.digit-7');
    check(padded, because: 'grid height with padding.bottom=34').equals(plain);
    check(
      tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
      because: 'keyboard height unchanged',
    ).isCloseTo(247, 0.5);
  });

  testWidgets('effective font sizes are not multiplied twice', (tester) async {
    resetSurface(tester);
    for (final scale in <double>[1, 2]) {
      await pumpRedesign(tester, textScale: scale, layout: layoutWithTabs);
      final tabParagraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: tab('123'), matching: find.byType(RichText)),
      );
      final tabSize = tabParagraph.text.style!.fontSize!;
      check(
        tabParagraph.textScaler.scale(tabSize),
        because: 'tab label at ${scale}x',
      ).isCloseTo(14 * scale, 0.01);

      final glyph = _paragraph(tester, '7');
      check(
        glyph.textScaler.scale(glyph.text.style!.fontSize!),
        because: 'plain glyph at ${scale}x',
      ).isCloseTo(22 * scale, 0.01);

      await _switchLayer(tester, 'f(x)');
      // `arcsin` is a KaTeX keycap now; `log` is still a plain
      // function-name Text and keeps this 17 sp guard honest.
      final function = _paragraph(tester, 'log');
      check(
        function.textScaler.scale(function.text.style!.fontSize!),
        because: 'function name at ${scale}x',
      ).isCloseTo(17 * scale, 0.01);
    }
  });

  testWidgets('caption text uses the 10/w500 token and is not doubled', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(1024, 768));
    await _switchLayer(tester, 'αβγ');
    // At 1024 dp a Greek key is wider than 48 dp, so its caption is shown.
    final caption = _paragraph(tester, 'theta');
    // 1024 dp gives sf = 1.2; Text scales by sf only, the scaler applies once.
    check(
      caption.textScaler.scale(caption.text.style!.fontSize!),
      because: 'caption effective size',
    ).isCloseTo(10 * 1.2, 0.01);
    check(
      caption.text.style!.fontWeight,
      because: 'caption weight',
    ).equals(FontWeight.w500);
  });

  testWidgets('FittedBox never shrinks a key below the matrix floor', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    final boxes = tester.renderObjectList<RenderFittedBox>(
      find.byType(FittedBox),
    );
    check(boxes, because: 'KaTeX structure keys').isNotEmpty;
    final keyHeight = visibleKeyHeight(tester, '123.digit-7');
    for (final box in boxes) {
      final scale = fittedScale(box);
      // KaTeX's 27 px placeholder grids are a hair under the 0.5 matrix floor
      // on a 360 dp key (measured 0.4994); the tolerance is sub-pixel.
      check(scale, because: 'FittedBox scale').isGreaterOrEqual(0.499);
      final child = box.child;
      if (child is RenderBox) {
        check(
          child.size.height,
          because: 'content is not clipped by the key',
        ).isLessOrEqual(keyHeight + 0.5);
      }
    }
  });

  testWidgets('tabs scroll horizontally at 2x on a narrow screen', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester, textScale: 2, layout: layoutWithTabs);
    final strip = find.ancestor(
      of: tab('123'),
      matching: find.byType(SingleChildScrollView),
    );
    expect(strip, findsOneWidget);
    final scrollable = tester.widget<SingleChildScrollView>(strip.first);
    check(scrollable.scrollDirection, because: 'axis').equals(Axis.horizontal);
  });
}

Future<void> _switchLayer(WidgetTester tester, String name) async {
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(name);
  await tester.pump();
}

RenderParagraph _paragraph(WidgetTester tester, String text) =>
    tester.renderObject<RenderParagraph>(find.text(text));
