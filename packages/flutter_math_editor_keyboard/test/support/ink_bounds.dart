/// Pixel-scanning helpers for the ink guards.
///
/// Renders one widget into a [RepaintBoundary] filled with a known colour,
/// then returns the logical-pixel bounding box of every pixel that is not that
/// fill colour, plus a coarse bitmap signature and column-run count. The
/// signature lets a test tell a real glyph from the font's `.notdef` tofu box.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show ColorScheme, Material, MaterialApp, MaterialType, ThemeData;

import 'test_fonts.dart' show keyboardSeed;

/// Bounding box of the non-fill pixels, in logical pixels relative to the box.
class InkBox {
  const InkBox({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.pixelCount,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final int pixelCount;

  bool get isEmpty => pixelCount == 0;

  @override
  String toString() =>
      'InkBox(l=$left, t=$top, w=$width, h=$height, px=$pixelCount)';
}

/// A raster probe: [box] plus a 16x16 ink signature and the number of
/// contiguous ink column runs (a solid bar has one run, "123" has three).
class InkProbe {
  const InkProbe({
    required this.box,
    required this.signature,
    required this.columnRuns,
  });

  final InkBox box;
  final String signature;
  final int columnRuns;

  @override
  String toString() =>
      'InkProbe($box, runs=$columnRuns, sig=${signature.substring(0, 16)}…)';
}

/// Pumps [child] centred in a [fill]-coloured box and scans its raster.
Future<InkProbe> captureInkProbe(
  WidgetTester tester, {
  required Widget child,
  required Size size,
  required Color fill,
  TextScaler textScaler = const TextScaler.linear(1),
  double pixelRatio = 3,
  int tolerance = 6,
}) async {
  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, textScaler: textScaler),
      child: MaterialApp(
        theme: ThemeData(
          fontFamily: 'Roboto',
          colorScheme: ColorScheme.fromSeed(seedColor: keyboardSeed),
        ),
        home: Material(
          type: MaterialType.transparency,
          child: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: ColoredBox(
                  color: fill,
                  child: Center(child: child),
                ),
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
  final fr = (fill.r * 255).round();
  final fg = (fill.g * 255).round();
  final fb = (fill.b * 255).round();

  var minX = widthPx;
  var minY = heightPx;
  var maxX = -1;
  var maxY = -1;
  var count = 0;
  final inkColumns = List<bool>.filled(widthPx, false);
  const grid = 16;
  final cells = List<bool>.filled(grid * grid, false);
  for (var y = 0; y < heightPx; y++) {
    for (var x = 0; x < widthPx; x++) {
      final i = (y * widthPx + x) * 4;
      // A fractional box edge leaves a partially-covered pixel blended with
      // the transparent backdrop; it is not glyph ink.
      if (pixels[i + 3] < 250) continue;
      final dR = (pixels[i] - fr).abs();
      final dG = (pixels[i + 1] - fg).abs();
      final dB = (pixels[i + 2] - fb).abs();
      if (dR <= tolerance && dG <= tolerance && dB <= tolerance) continue;
      count++;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
      inkColumns[x] = true;
      final cx = (x * grid / widthPx).floor().clamp(0, grid - 1);
      final cy = (y * grid / heightPx).floor().clamp(0, grid - 1);
      cells[cy * grid + cx] = true;
    }
  }
  final box = count == 0
      ? const InkBox(left: 0, top: 0, width: 0, height: 0, pixelCount: 0)
      : InkBox(
          left: minX / pixelRatio,
          top: minY / pixelRatio,
          width: (maxX - minX + 1) / pixelRatio,
          height: (maxY - minY + 1) / pixelRatio,
          pixelCount: count,
        );

  var runs = 0;
  var inRun = false;
  for (final column in inkColumns) {
    if (column && !inRun) {
      runs++;
      inRun = true;
    } else if (!column) {
      inRun = false;
    }
  }
  final signature = String.fromCharCodes(
    cells.map((ink) => ink ? '1'.codeUnitAt(0) : '0'.codeUnitAt(0)),
  );
  return InkProbe(box: box, signature: signature, columnRuns: runs);
}

/// Scans the raster of a [RepaintBoundary] cropped to [localRect] (relative to
/// the boundary's top-left, in logical pixels). Unlike [captureInk] this sees
/// the REAL rendered key: padding, hint badge and all.
Future<InkBox> captureRegionInk(
  WidgetTester tester, {
  required GlobalKey boundaryKey,
  required Rect localRect,
  required Iterable<Color> fills,
  double pixelRatio = 3,
  int tolerance = 6,
  int backgroundFloor = 200,
}) async {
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

  final x0 = (localRect.left * pixelRatio).round().clamp(0, widthPx - 1);
  final x1 = (localRect.right * pixelRatio).round().clamp(0, widthPx);
  final y0 = (localRect.top * pixelRatio).round().clamp(0, heightPx - 1);
  final y1 = (localRect.bottom * pixelRatio).round().clamp(0, heightPx);
  final bg = fills
      .map(
        (c) => <int>[
          (c.r * 255).round(),
          (c.g * 255).round(),
          (c.b * 255).round(),
        ],
      )
      .toList();

  var minX = x1;
  var minY = y1;
  var maxX = x0 - 1;
  var maxY = y0 - 1;
  var count = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = (y * widthPx + x) * 4;
      if (pixels[i + 3] < 250) continue;
      final isFill = bg.any(
        (c) =>
            (pixels[i] - c[0]).abs() <= tolerance &&
            (pixels[i + 1] - c[1]).abs() <= tolerance &&
            (pixels[i + 2] - c[2]).abs() <= tolerance,
      );
      // A key's drop shadow and anti-aliased rounded edge are light blends;
      // only genuinely dark pixels (glyph + hint ink) count as content.
      final isLight =
          pixels[i] >= backgroundFloor &&
          pixels[i + 1] >= backgroundFloor &&
          pixels[i + 2] >= backgroundFloor;
      if (isFill || isLight) continue;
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

/// Convenience wrapper returning only the ink bounding box.
Future<InkBox> captureInk(
  WidgetTester tester, {
  required Widget child,
  required Size size,
  required Color fill,
  TextScaler textScaler = const TextScaler.linear(1),
  double pixelRatio = 3,
  int tolerance = 6,
}) async {
  final probe = await captureInkProbe(
    tester,
    child: child,
    size: size,
    fill: fill,
    textScaler: textScaler,
    pixelRatio: pixelRatio,
    tolerance: tolerance,
  );
  return probe.box;
}
