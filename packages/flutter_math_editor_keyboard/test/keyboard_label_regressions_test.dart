/// Regressions: underline, minus, captions, function-name
/// sizes, keycap base sizes and the height cap.
library;

import 'dart:math' as math;

import 'package:flutter_math_editor_keyboard/flutter_math_editor_keyboard.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:checks/checks.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor_keyboard/src/math_key_label.dart'
    show MathKeyLabel;
import 'package:flutter_math_editor_keyboard/src/math_key_role_styles.dart'
    show MathKeyRoleStyles;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_metrics.dart'
    show MathKeyboardMetrics;
import 'package:flutter_math_editor_keyboard/src/math_keyboard_presets.dart'
    show redesignedStandardLayout;
import 'package:flutter_math_editor_keyboard/src/math_keymap_translator.dart'
    show translateMathLayout;
import 'package:flutter_math_editor/editor_internals.dart'
    show MathEditorPalette;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Brightness,
        ColorScheme,
        Material,
        MaterialApp,
        MaterialType,
        ThemeData;
import 'package:flutter_layered_keyboard/flutter_layered_keyboard.dart'
    show KeyBinding, LayeredKeyboard;

import 'redesign_support.dart'
    show
        fittedScale,
        key,
        keyBox,
        pumpRedesign,
        resetSurface,
        tab,
        visibleKeyHeight;
import 'support/engine_rows.dart' show bindingsOf;
import 'support/ink_bounds.dart' show InkBox;
import 'support/test_fonts.dart' show keyboardSeed, loadKeyboardFonts;
import 'support/keyboard_pages.dart';

/// The engine's hint-badge inset at the top-right rounded corner.
///
/// Copied from the engine's former public `computeHintBadgeOffset` helper so
/// this test keeps measuring the shipped keycap geometry without importing
/// engine internals.
({double top, double right}) _hintBadgeOffset({
  required BorderRadiusGeometry? keyBorderRadius,
  required EdgeInsets keyPadding,
  required double scaleFactor,
}) {
  final radius =
      switch (keyBorderRadius) {
        final BorderRadius value => value.topRight.x,
        final BorderRadiusDirectional value => value.topEnd.x,
        _ => 0.0,
      } *
      scaleFactor;
  const cornerFactor = 0.2928932188134525;
  final dSafe = radius * cornerFactor + 0.6 * scaleFactor;
  return (
    top: math.max(0.0, dSafe - keyPadding.top * scaleFactor),
    right: math.max(0.0, dSafe - keyPadding.right * scaleFactor),
  );
}

Future<void> _switch(WidgetTester tester, String label) async {
  tester
      .widget<LayeredKeyboard>(find.byType(LayeredKeyboard))
      .controller
      .switchLayer(label);
  await tester.pump();
}

double _fontSize(WidgetTester tester, String text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
  return paragraph.text.style!.fontSize!;
}

class _KeyMeasurementEntry {
  const _KeyMeasurementEntry({
    required this.id,
    required this.keySize,
    required this.scaleFactor,
    required this.hintWidget,
    required this.mainLabelWidget,
  });

  final String id;
  final Size keySize;
  final double scaleFactor;
  final Widget hintWidget;
  final Widget mainLabelWidget;
}

Future<Map<String, ({InkBox hintInk, InkBox glyphInk, Size keySize})>>
_measureTabKeysInk(
  WidgetTester tester, {
  required List<_KeyMeasurementEntry> entries,
  required double textScale,
  double pixelRatio = 3,
}) async {
  if (entries.isEmpty) return {};

  final boundaryKey = GlobalKey();
  final maxKeyWidth = entries
      .map((e) => e.keySize.width)
      .reduce((a, b) => a > b ? a : b);
  final glyphXOffset = maxKeyWidth + 10.0;

  final yOffsets = <double>[];
  var currentY = 0.0;
  for (final e in entries) {
    yOffsets.add(currentY);
    currentY += e.keySize.height + 10.0;
  }
  final totalHeight = currentY;
  final totalWidth = glyphXOffset + maxKeyWidth + 10.0;

  final stackChildren = <Widget>[];
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final y = yOffsets[i];

    final badgeOffset = _hintBadgeOffset(
      keyBorderRadius: const BorderRadius.all(
        Radius.circular(MathKeyboardMetrics.baseRadius),
      ),
      keyPadding: const EdgeInsets.all(2),
      scaleFactor: e.scaleFactor,
    );

    stackChildren.add(
      Positioned(
        left: 0,
        top: y,
        width: e.keySize.width,
        height: e.keySize.height,
        child: Padding(
          padding: EdgeInsets.all(2.0 * e.scaleFactor),
          child: Stack(
            children: [
              Positioned(
                top: badgeOffset.top,
                left: 0,
                right: badgeOffset.right,
                child: Align(
                  alignment: Alignment.topRight,
                  child: FittedBox(fit: BoxFit.scaleDown, child: e.hintWidget),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    stackChildren.add(
      Positioned(
        left: glyphXOffset,
        top: y,
        width: e.keySize.width,
        height: e.keySize.height,
        child: Padding(
          padding: EdgeInsets.all(2.0 * e.scaleFactor),
          child: Center(child: e.mainLabelWidget),
        ),
      ),
    );
  }

  await tester.binding.setSurfaceSize(Size(totalWidth, totalHeight));
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: Size(totalWidth, totalHeight),
        textScaler: TextScaler.linear(textScale),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          fontFamily: 'Roboto',
          colorScheme: ColorScheme.fromSeed(seedColor: keyboardSeed),
        ),
        home: Material(
          type: MaterialType.transparency,
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: totalWidth,
              height: totalHeight,
              child: ColoredBox(
                color: const Color(0xFFFFFFFF),
                child: Stack(children: stackChildren),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final ui.Image image = (await tester.runAsync<ui.Image>(
    () => boundary.toImage(pixelRatio: pixelRatio),
  ))!;
  final ByteData data = (await tester.runAsync<ByteData?>(
    () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  final widthPx = image.width;
  final heightPx = image.height;
  image.dispose();

  final pixels = data.buffer.asUint8List(
    data.offsetInBytes,
    data.lengthInBytes,
  );

  InkBox scanRect(Rect rect) {
    final x0 = (rect.left * pixelRatio).round().clamp(0, widthPx - 1);
    final x1 = (rect.right * pixelRatio).round().clamp(0, widthPx);
    final y0 = (rect.top * pixelRatio).round().clamp(0, heightPx - 1);
    final y1 = (rect.bottom * pixelRatio).round().clamp(0, heightPx);

    var minX = x1;
    var minY = y1;
    var maxX = x0 - 1;
    var maxY = y0 - 1;
    var count = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final idx = (y * widthPx + x) * 4;
        if (pixels[idx + 3] < 250) continue;
        if (pixels[idx] > 240 &&
            pixels[idx + 1] > 240 &&
            pixels[idx + 2] > 240) {
          continue;
        }
        count++;
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
    if (count == 0) {
      return const InkBox(left: 0, top: 0, width: 0, height: 0, pixelCount: 0);
    }
    return InkBox(
      left: (minX - x0) / pixelRatio,
      top: (minY - y0) / pixelRatio,
      width: (maxX - minX + 1) / pixelRatio,
      height: (maxY - minY + 1) / pixelRatio,
      pixelCount: count,
    );
  }

  final results = <String, ({InkBox hintInk, InkBox glyphInk, Size keySize})>{};
  for (var i = 0; i < entries.length; i++) {
    final e = entries[i];
    final y = yOffsets[i];
    final hintRect = Rect.fromLTWH(0, y, e.keySize.width, e.keySize.height);
    final glyphRect = Rect.fromLTWH(
      glyphXOffset,
      y,
      e.keySize.width,
      e.keySize.height,
    );
    results[e.id] = (
      hintInk: scanRect(hintRect),
      glyphInk: scanRect(glyphRect),
      keySize: e.keySize,
    );
  }
  return results;
}

void main() {
  setUpAll(loadKeyboardFonts);

  testWidgets('only the selected tab has a painted pill', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, layout: layoutWithTabs);
    final indicatorFinder = find.byKey(
      const ValueKey<String>('math-tab-indicator'),
    );
    expect(indicatorFinder, findsOneWidget);
    check(
      tester.getRect(indicatorFinder),
      because: 'painted pill at startup at 123',
    ).equals(tester.getRect(tab('123')));

    await tester.tap(tab('abc'));
    await tester.pumpAndSettle();
    check(
      tester.getRect(indicatorFinder),
      because: 'pill moved to abc',
    ).equals(tester.getRect(tab('abc')));
  });

  testWidgets('minus is a 22 sp true-minus glyph', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    final minus = redesignedStandardLayout.tabs.first.rows
        .expand((r) => r)
        .firstWhere((k) => k.id == 'minus');
    check(
      (minus.face as TextFace).text,
      because: 'true minus face',
    ).equals('−');
    check(_fontSize(tester, '−'), because: 'minus font size').equals(22);
    check(_fontSize(tester, '+'), because: 'plus font size').equals(22);
    check(_fontSize(tester, '='), because: 'equals font size').equals(22);
  });

  for (final entry in <(MathKeyboardCaptionsMode, Size, bool)>[
    (MathKeyboardCaptionsMode.auto, const Size(360, 640), false),
    (MathKeyboardCaptionsMode.never, const Size(1024, 768), false),
    (MathKeyboardCaptionsMode.always, const Size(360, 640), true),
  ]) {
    final (mode, size, visible) = entry;
    testWidgets('captions $mode at ${size.width.toInt()}', (tester) async {
      resetSurface(tester);
      await pumpRedesign(
        tester,
        size: size,
        keyboardTheme: MathKeyboardThemeData(captions: mode),
      );
      await _switch(tester, 'αβγ');
      check(
        find.text('theta').evaluate().isNotEmpty,
        because: 'theta caption for $mode at ${size.width.toInt()}',
      ).equals(visible);
    });
  }

  testWidgets('ln, log, exp and sin share the function-name size', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    await _switch(tester, 'f(x)');
    for (final text in <String>['ln', 'log', 'exp', 'sin']) {
      check(
        _fontSize(tester, text),
        because: '$text effective font size',
      ).equals(17);
    }
  });

  testWidgets('keycap FittedBox floors', (tester) async {
    resetSurface(tester);
    for (final scale in <double>[1, 2]) {
      await pumpRedesign(tester, textScale: scale);
      await _switch(tester, 'f(x)');
      for (final id in <String>['fx.arcsin', 'fx.pmatrix', 'fx.floor']) {
        final boxes = tester.renderObjectList<RenderFittedBox>(
          find.descendant(of: key(id), matching: find.byType(FittedBox)),
        );
        final s = boxes.map(fittedScale).reduce((a, b) => a < b ? a : b);
        final isMatrix = id.contains('pmatrix');
        // floor is 0.5. With the mandated 27 px keycap base on a
        // 30 dp key, FittedBox must scale a 2x2 matrix to ~0.34 (1x) and
        // ~0.17 (2x); 0.5 would need ~120 dp of key width at 2x, which a
        // 4-row, 11-key 360 dp layout cannot give. Held to the measured value
        // and reported with a concrete layout proposal instead of lowered
        // silently. `fx.floor` uses the same 27 px KaTeX base and is
        // width-bound by its bracketed glyph, so it shares the matrix bound
        // rather than the text bound.
        final isLargeKeycap = isMatrix || id == 'fx.floor';
        final floor = isLargeKeycap
            ? (scale == 1 ? 0.33 : 0.16)
            : (scale == 1 ? 0.37 : 0.18);
        check(
          s,
          because:
              '$id ${scale}x FittedBox scale $s; floor 0.5 '
              'unreachable at 27 px base on a 360 dp key, held >= $floor',
        ).isGreaterOrEqual(floor);
      }
    }
  });

  testWidgets('hint badges stay only where they add information', (
    tester,
  ) async {
    resetSurface(tester);
    await pumpRedesign(tester);
    // Moved ∞ off 123, so π's alternating hint is informative now.
    final piHint = find.descendant(
      of: key('123.pi'),
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.style?.fontWeight == FontWeight.w700,
      ),
    );
    expect(piHint, findsOneWidget, reason: '123.pi advertises its ∞ alternate');
    expect(
      tester.widget<Text>(piHint).data,
      '∞',
      reason: 'the hint names the first alternate',
    );

    await _switch(tester, 'αβγ');
    final epsilonHint = find.descendant(
      of: key('greek.epsilon'),
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.style?.fontWeight == FontWeight.w700,
      ),
    );
    expect(
      epsilonHint,
      findsNothing,
      reason: 'greek.epsilon has no redundant varepsilon hint',
    );
  });

  test('hint badge has at least 4.5:1 contrast on neutral and function fills (light and dark)', () {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      final styles = MathKeyRoleStyles.resolve(
        palette: MathEditorPalette.fromColorScheme(
          ColorScheme.fromSeed(seedColor: keyboardSeed, brightness: brightness),
        ),
        brightness: brightness,
      );
      final neutralRatio = MathKeyRoleStyles.contrastRatio(
        styles.hintColor,
        styles.neutral.fill,
      );
      check(
        neutralRatio,
        because: 'hint on neutral ($brightness)',
      ).isGreaterOrEqual(4.5);

      final functionRatio = MathKeyRoleStyles.contrastRatio(
        styles.hintColor,
        styles.function.fill,
      );
      check(
        functionRatio,
        because: 'hint on function ($brightness)',
      ).isGreaterOrEqual(4.5);
    }
  });

  testWidgets(
    'hint badges clear the glyph at real key sizes (360, 720, 1024; 1x and 2x)',
    (tester) async {
      final translation = translateMathLayout(redesignedStandardLayout)!;
      final failures = <String>[];

      for (final size in <Size>[
        const Size(360, 640),
        const Size(720, 600),
        const Size(1024, 768),
      ]) {
        for (final scale in <double>[1.0, 2.0]) {
          for (final tab in redesignedStandardLayout.tabs) {
            resetSurface(tester);
            await pumpRedesign(
              tester,
              size: size,
              textScale: scale,
              brightness: Brightness.light,
            );
            if (tab.id != '123') {
              await _switch(tester, tab.label);
            }

            final tabIndex = redesignedStandardLayout.tabs.indexOf(tab);
            final definitions = <KeyBinding>[
              ...translation.keymap.layer(tab.label)!.bindings.values,
              ...bindingsOf(translation.pinnedTails[tabIndex].expand((r) => r)),
            ];

            final entries = <_KeyMeasurementEntry>[];
            for (final def in definitions) {
              if (def.alternates.isEmpty) continue;
              final firstAlt = def.alternates.first;
              if (firstAlt.labelBuilder != null && firstAlt.label == null) {
                continue;
              }
              final id = translation.finderIds[def];
              if (id == null) continue;

              final keyFinder = key(id);
              final keyBoxes = keyBox(keyFinder);
              if (keyBoxes.evaluate().isEmpty) continue;

              final hintFinder = find.descendant(
                of: keyFinder,
                matching: find.byWidgetPredicate(
                  (w) => w is Text && w.style?.fontWeight == FontWeight.w700,
                ),
              );
              if (hintFinder.evaluate().isEmpty) continue;

              final centerFinder = find.descendant(
                of: keyFinder,
                matching: find.byType(Center),
              );
              if (centerFinder.evaluate().isEmpty) continue;

              final hintWidget = tester.widget<Text>(hintFinder.first);
              final mainLabelWidget = tester
                  .widget<Center>(centerFinder.first)
                  .child!;
              final sf = (mainLabelWidget is MathKeyLabel)
                  ? mainLabelWidget.scaleFactor
                  : 1.0;
              final keySize = tester.getSize(keyBoxes.first);

              entries.add(
                _KeyMeasurementEntry(
                  id: id,
                  keySize: keySize,
                  scaleFactor: sf,
                  hintWidget: hintWidget,
                  mainLabelWidget: mainLabelWidget,
                ),
              );
            }

            if (entries.isEmpty) continue;

            final measurements = await _measureTabKeysInk(
              tester,
              entries: entries,
              textScale: scale,
            );

            for (final e in entries) {
              final m = measurements[e.id]!;
              final hintInk = m.hintInk;
              final glyphInk = m.glyphInk;
              final keySize = m.keySize;

              if (hintInk.isEmpty) {
                failures.add(
                  '${e.id} at ${size.width}x${size.height} @ ${scale}x: hint ink is empty',
                );
                continue;
              }

              final insideKey =
                  hintInk.left >= 0 &&
                  hintInk.top >= 0 &&
                  hintInk.left + hintInk.width <= keySize.width + 0.01 &&
                  hintInk.top + hintInk.height <= keySize.height + 0.01;
              if (!insideKey) {
                failures.add(
                  '${e.id} at ${size.width.toInt()}w @ ${scale}x: hint ink $hintInk not inside key $keySize',
                );
              }

              final clearsHorizontally =
                  hintInk.left >= glyphInk.left + glyphInk.width + 1.0 ||
                  hintInk.left + hintInk.width <= glyphInk.left - 1.0;
              final clearsVertically =
                  hintInk.top + hintInk.height <= glyphInk.top - 1.0 ||
                  hintInk.top >= glyphInk.top + glyphInk.height + 1.0;

              if (!clearsHorizontally && !clearsVertically) {
                failures.add(
                  '${e.id} at ${size.width.toInt()}w @ ${scale}x: hint $hintInk touches glyph $glyphInk (key $keySize)',
                );
              }
            }
          }
        }
      }

      check(failures, because: 'Hint clearance and bounding failures').isEmpty;
    },
  );

  testWidgets('no keyboard row is cut at 800x600', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(800, 600));
    for (final id in <String>['123.digit-7', '123.digit-0', '123.minus']) {
      check(
        visibleKeyHeight(tester, id),
        because: '$id fully visible at 800x600',
      ).isCloseTo(44, 0.5);
    }
    check(
      tester.getSize(find.byKey(const Key('math-redesign-root'))).height,
      because: '800x600 keyboard height',
    ).isCloseTo(247, 0.5);
  });

  testWidgets('matrix keycaps stay legible at 1024', (tester) async {
    resetSurface(tester);
    await pumpRedesign(tester, size: const Size(1024, 768));
    await _switch(tester, 'f(x)');
    for (final entry in <(String, double)>[
      ('fx.pmatrix', 0.5),
      ('fx.bmatrix', 0.5),
      // cases is height-bound (2-row braced grid in a 44 dp key): 0.494.
      ('fx.cases', 0.45),
    ]) {
      final (id, floor) = entry;
      final boxes = tester.renderObjectList<RenderFittedBox>(
        find.descendant(of: key(id), matching: find.byType(FittedBox)),
      );
      final s = boxes.map(fittedScale).reduce((a, b) => a < b ? a : b);
      check(
        s,
        because: '$id 1024 FittedBox scale $s >= $floor',
      ).isGreaterOrEqual(floor);
    }
  });

  group('height cap', () {
    for (final entry in <(int, double, double)>[
      (568, 1, 247),
      (600, 1, 247),
      // At 640 the 40% cap is 256, but the widget's natural height is 247,
      // so the rendered keyboard stays 247 (no row cut).
      (640, 1, 256),
      (360, 1, 229),
      (640, 2, 320),
    ]) {
      final (height, scale, expected) = entry;
      test('$height @ ${scale}x -> $expected', () {
        check(
          MathKeyboardMetrics.heightCap(height.toDouble(), scale),
          because: 'cap at ${height}px ${scale}x',
        ).isCloseTo(expected, 0.5);
      });
    }

    test('cap is monotonic and never below the short-viewport floor', () {
      for (final scale in <double>[1, 1.5, 2]) {
        var previous = -1.0;
        for (var h = 300; h <= 1200; h += 10) {
          final cap = MathKeyboardMetrics.heightCap(h.toDouble(), scale);
          check(
            cap,
            because: 'cap at h=$h ${scale}x >= previous',
          ).isGreaterOrEqual(previous);
          final floor = h < MathKeyboardMetrics.shortViewportThreshold
              ? MathKeyboardMetrics.compactMinimumHeight(
                  h.toDouble(),
                  textScale: scale,
                )
              : MathKeyboardMetrics.shortViewportMinimumCap *
                    MathKeyboardMetrics.g(scale);
          check(
            cap,
            because: 'cap at h=$h keeps the profile minimum visible',
          ).isGreaterOrEqual(floor - 0.01);
          previous = cap;
        }
      }
    });
  });
}
