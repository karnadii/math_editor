// Ported from the upstream `katex` package:
//   packages/katex/lib/src/render/box_painter.dart
// Copyright (c) 2026 Dominik — MIT License. See the third-party notice in the repository root NOTICE file.

/// Low-level drawing of individual `BoxNode` leaves onto a Flutter [Canvas].
///
/// This is the pure-consumer half of the ported painter: it never parses or
/// builds a box tree, and it has no animation or editor state. The render
/// object builds a paint plan in one traversal and calls these methods from the
/// deferred draw operations. Geometry helpers expose the same painted shapes
/// for render-side overlap disambiguation.
///
/// Box dimensions are in **em**; [fontSize] converts them to logical pixels.
/// Every method receives the box's left edge [x] and its baseline [baselineY]
/// in pixels (y grows downward, Flutter's convention).
library;

import 'dart:collection';
import 'dart:typed_data' show Float64List;

import 'package:flutter/foundation.dart'
    show listEquals, precisionErrorTolerance;
import 'package:flutter/painting.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:meta/meta.dart';

import 'font_mapping.dart';
import 'painted_shape.dart';
import 'svg_path_parser.dart';

/// SVG path data is re-parsed on every paint otherwise. The bounded
/// cache of immutable [Path] objects lives on each painter, so it is
/// never process-wide mutable state.
const int _maxSvgPathCache = 256;

/// Constructor hook for the `TextPainter`s held by [MathBoxPainter].
///
/// Production code uses the default implementation; tests inject one to
/// observe creation and disposal.
typedef MathTextPainterFactory = TextPainter Function({
  required TextSpan text,
  required TextDirection textDirection,
});

/// Draws the leaves of a `BoxNode` tree, caching laid-out glyphs by identity.
final class MathBoxPainter {
  /// Upper bound on simultaneously cached `TextPainter`s.
  static const int maxGlyphCacheSize = 256;

  /// Creates a painter converting em to pixels at [fontSize] pixels per em.
  MathBoxPainter(double fontSize, {MathTextPainterFactory? createTextPainter})
    : _fontSize = fontSize,
      _createTextPainter = createTextPainter ?? _defaultTextPainter;

  static TextPainter _defaultTextPainter({
    required TextSpan text,
    required TextDirection textDirection,
  }) => TextPainter(text: text, textDirection: textDirection);

  final MathTextPainterFactory _createTextPainter;

  double _fontSize;

  /// The app's own fonts for letters the KaTeX fonts lack, tried first.
  /// Changing them drops the glyph cache.
  List<String> get fontFamilyFallback => _fontFamilyFallback;
  List<String> _fontFamilyFallback = const <String>[];

  set fontFamilyFallback(List<String> value) {
    if (listEquals(value, _fontFamilyFallback)) return;
    _fontFamilyFallback = value;
    clearGlyphCache();
  }

  /// Logical pixels per em. Changing it drops the glyph cache, since cached
  /// [TextPainter]s are laid out at a fixed size.
  double get fontSize => _fontSize;

  set fontSize(double value) {
    if (value == _fontSize) return;
    _fontSize = value;
    // Cached painters were laid out at the old size.
    clearGlyphCache();
  }

  // Bounded LRU of laid-out TextPainters keyed by (text, font, size, colour,
  // direction of a run).
  // Map literals are insertion-ordered; a hit is reinserted to mark it recent.
  final LinkedHashMap<_GlyphKey, TextPainter> _glyphCache =
      LinkedHashMap<_GlyphKey, TextPainter>();

  /// Number of painters currently held by the cache.
  int get glyphCacheLength => _glyphCache.length;

  /// Bounded per-painter cache of parsed SVG paths.
  final Map<String, Path> _svgPathCache = <String, Path>{};

  Path _cachedSvgPath(String data) => _svgPathCache.putIfAbsent(data, () {
    if (_svgPathCache.length >= _maxSvgPathCache) {
      _svgPathCache.remove(_svgPathCache.keys.first);
    }
    return parseSvgPath(data);
  });

  /// Drops every cached painter, for example because the fonts have changed.
  void clearGlyphCache() {
    for (final painter in _glyphCache.values) {
      painter.dispose();
    }
    _glyphCache.clear();
  }

  /// Releases every cached painter. Called when the render box is disposed.
  void dispose() => clearGlyphCache();

  /// Paints a single glyph with its baseline at [baselineY] and left at [x].
  void paintGlyph(
    Canvas canvas,
    GlyphNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    final tp = _textPainterFor(node, color);
    // `skew`/`italic` are metadata consumed by builders and are baked into the
    // box tree — they must NOT offset the glyph here, or slanted glyphs get
    // pushed into following content (mirrors the SVG serializer).
    final dx = x;
    // TextPainter paints from the top-left; shift up by the distance from the
    // text's top to its alphabetic baseline so the glyph baseline lands on
    // baselineY.
    final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    final dy = baselineY - ascent;
    tp.paint(canvas, Offset(dx, dy));
  }

  TextPainter _textPainterFor(GlyphNode node, Color color) => _cachedPainter(
    _GlyphKey(
      text: node.text,
      fontName: node.font.fontName,
      variant: node.font.variant,
      sizePx: node.size * fontSize,
      colorValue: color.toARGB32(),
    ),
    () => _createTextPainter(
      text: TextSpan(
        text: node.text,
        style: textStyleFor(node.font, node.size * fontSize, color: color),
      ),
      textDirection: TextDirection.ltr,
    ),
  );

  TextPainter _textRunPainterFor(TextRunNode node, Color color) {
    final direction = node.rtl ? TextDirection.rtl : TextDirection.ltr;
    return _cachedPainter(
      _GlyphKey(
        text: node.text,
        fontName: node.font.fontName,
        variant: node.font.variant,
        sizePx: node.size * fontSize,
        colorValue: color.toARGB32(),
        runDirection: direction,
      ),
      () => _createTextPainter(
        text: TextSpan(
          text: node.text,
          style: textRunStyleFor(
            node.font,
            node.size * fontSize,
            color: color,
            fontFamilyFallback: _fontFamilyFallback,
          ),
        ),
        textDirection: direction,
        // The run starts at its left edge in both directions.
      )..textAlign = TextAlign.left,
    );
  }

  TextPainter _cachedPainter(_GlyphKey key, TextPainter Function() create) {
    final cached = _glyphCache.remove(key);
    if (cached != null) {
      _glyphCache[key] = cached; // LRU touch.
      return cached;
    }
    final tp = create()..layout();
    if (_glyphCache.length >= maxGlyphCacheSize) {
      _glyphCache.remove(_glyphCache.keys.first)?.dispose();
    }
    _glyphCache[key] = tp;
    return tp;
  }

  /// Paints a rule (fraction bar, sqrt line, underline) as a filled rect, or
  /// as a dashed line when [RuleNode.isDashed] is set.
  void paintRule(
    Canvas canvas,
    RuleNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    final top = baselineY - node.height * fontSize;
    final bottom = baselineY + node.depth * fontSize;
    final left = x;
    final right = x + node.width * fontSize;
    if (node.isDashed) {
      // Dashed line down the long axis (`:` / `\hdashline`). Stroke width =
      // the thin dimension; dash cadence ~3x the stroke (browser look).
      final w = right - left;
      final h = bottom - top;
      final isVertical = h >= w;
      final sw = isVertical ? w : h;
      final dash = sw * 3;
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw;
      final double sx;
      final double sy;
      final double ex;
      final double ey;
      if (isVertical) {
        sx = ex = left + w / 2;
        sy = top;
        ey = bottom;
      } else {
        sy = ey = top + h / 2;
        sx = left;
        ex = right;
      }
      final total = isVertical ? (ey - sy) : (ex - sx);
      final dx = isVertical ? 0.0 : 1.0;
      final dy = isVertical ? 1.0 : 0.0;
      var pos = 0.0;
      while (pos < total) {
        final segEnd = (pos + dash).clamp(0.0, total);
        canvas.drawLine(
          Offset(sx + dx * pos, sy + dy * pos),
          Offset(sx + dx * segEnd, sy + dy * segEnd),
          paint,
        );
        pos += dash * 2; // dash + equal gap
      }
      return;
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), paint);
  }

  /// Paints an SVG path (stretchy delimiter or sqrt surd), mapping its viewBox
  /// onto the node's box and honoring [SvgPreserveAspectRatio].
  void paintSvgPath(
    Canvas canvas,
    SvgPathNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    if (node.pathData.isEmpty ||
        node.viewBoxWidth <= 0 ||
        node.viewBoxHeight <= 0) {
      return;
    }
    final path = _cachedSvgPath(node.pathData);

    // Destination rect (pixels): box-x [0,width], box-y [-height,+depth].
    final dstLeft = x;
    final dstTop = baselineY - node.height * fontSize;
    final dstW = node.width * fontSize;
    final dstH = (node.height + node.depth) * fontSize;
    if (dstW <= 0 || dstH <= 0) {
      return;
    }

    final sx = dstW / node.viewBoxWidth;
    final sy = dstH / node.viewBoxHeight;

    canvas
      ..save()
      // Clip to the box so the (slice) overflow of a 400em-wide surd viewBox
      // is cut to the box, exactly like the SVG renderer.
      ..clipRect(Rect.fromLTWH(dstLeft, dstTop, dstW, dstH))
      ..translate(dstLeft, dstTop);

    switch (node.preserveAspectRatio) {
      case SvgPreserveAspectRatio.none:
        // Non-uniform stretch to fill the box.
        canvas.scale(sx, sy);
      case SvgPreserveAspectRatio.xMinYMinSlice:
        // Uniform cover scale, top-left anchored, overflow clipped.
        final s = sx > sy ? sx : sy;
        canvas.scale(s, s);
      case SvgPreserveAspectRatio.xMaxYMinSlice:
        // Uniform cover, top-right anchored (arrowhead at the right end).
        final s = sx > sy ? sx : sy;
        final dx = dstW - node.viewBoxWidth * s;
        canvas
          ..translate(dx, 0)
          ..scale(s, s);
      case SvgPreserveAspectRatio.xMidYMinSlice:
        // Uniform cover, top-center anchored (stretchy brace center).
        final s = sx > sy ? sx : sy;
        final dx = (dstW - node.viewBoxWidth * s) / 2;
        canvas
          ..translate(dx, 0)
          ..scale(s, s);
    }

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas
      ..drawPath(path, paint)
      ..restore();
  }

  /// Returns the actual filled rule or dashed stroke segments painted by
  /// [paintRule], tagged with their visual [line].
  List<PaintedShape> ruleHitShapes(
    RuleNode node,
    double x,
    double baselineY, {
    required int line,
  }) {
    final top = baselineY - node.height * _fontSize;
    final bottom = baselineY + node.depth * _fontSize;
    final left = x;
    final right = x + node.width * _fontSize;
    final rect = Rect.fromLTRB(left, top, right, bottom);
    if (!node.isDashed) {
      return <PaintedShape>[PaintedShape.fillRect(line: line, rect: rect)];
    }
    final width = rect.width;
    final height = rect.height;
    final isVertical = height >= width;
    final strokeWidth = isVertical ? width : height;
    final dash = strokeWidth * 3;
    if (strokeWidth <= 0 || dash <= 0) return const <PaintedShape>[];
    final startX = isVertical ? left + width / 2 : left;
    final startY = isVertical ? top : top + height / 2;
    final total = isVertical ? height : width;
    final shapes = <PaintedShape>[];
    for (var position = 0.0; position < total; position += dash * 2) {
      final end = (position + dash).clamp(0.0, total);
      shapes.add(
        PaintedShape.strokeLine(
          line: line,
          start: Offset(
            startX + (isVertical ? 0 : position),
            startY + (isVertical ? position : 0),
          ),
          end: Offset(
            startX + (isVertical ? 0 : end),
            startY + (isVertical ? end : 0),
          ),
          strokeWidth: strokeWidth,
        ),
      );
    }
    return shapes;
  }

  /// Returns the exact clipped SVG fill geometry painted by [paintSvgPath].
  Path? svgHitPath(SvgPathNode node, double x, double baselineY) {
    if (node.pathData.isEmpty ||
        node.viewBoxWidth <= 0 ||
        node.viewBoxHeight <= 0) {
      return null;
    }
    final dst = Rect.fromLTWH(
      x,
      baselineY - node.height * _fontSize,
      node.width * _fontSize,
      (node.height + node.depth) * _fontSize,
    );
    if (dst.width <= 0 || dst.height <= 0) return null;
    final sx = dst.width / node.viewBoxWidth;
    final sy = dst.height / node.viewBoxHeight;
    var scaleX = sx;
    var scaleY = sy;
    var offsetX = 0.0;
    switch (node.preserveAspectRatio) {
      case SvgPreserveAspectRatio.none:
        break;
      case SvgPreserveAspectRatio.xMinYMinSlice:
        final s = sx > sy ? sx : sy;
        scaleX = s;
        scaleY = s;
      case SvgPreserveAspectRatio.xMaxYMinSlice:
        final s = sx > sy ? sx : sy;
        scaleX = s;
        scaleY = s;
        offsetX = dst.width - node.viewBoxWidth * s;
      case SvgPreserveAspectRatio.xMidYMinSlice:
        final s = sx > sy ? sx : sy;
        scaleX = s;
        scaleY = s;
        offsetX = (dst.width - node.viewBoxWidth * s) / 2;
    }
    final matrix = Float64List.fromList(<double>[
      scaleX,
      0,
      0,
      0,
      0,
      scaleY,
      0,
      0,
      0,
      0,
      1,
      0,
      dst.left + offsetX,
      dst.top,
      0,
      1,
    ]);
    final transformed = _cachedSvgPath(node.pathData).transform(matrix);
    final clip = Path()..addRect(dst);
    return Path.combine(PathOperation.intersect, transformed, clip);
  }

  /// Paints only the enclose decorations (frame/fill/strikes/phase).
  void paintEncloseDecorations(
    Canvas canvas,
    EncloseNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    // Decorations span the child's box: x in [x, x+width], y in
    // [baselineY-height, baselineY+depth]. y grows downward.
    final left = x;
    final right = x + node.width * fontSize;
    final top = baselineY - node.height * fontSize;
    final bottom = baselineY + node.depth * fontSize;
    final hasBox = node.notations.contains(EncloseNotation.box);
    final hasActuarial = node.notations.contains(EncloseNotation.actuarial);

    // Background fill (behind the child).
    final bg = parseColor(node.backgroundColor);
    if (bg != null) {
      canvas.drawRect(
        Rect.fromLTRB(left, top, right, bottom),
        Paint()
          ..color = bg
          ..style = PaintingStyle.fill,
      );
    }

    // Full frame (box): stroked rect inset by half the border width.
    if (hasBox && node.borderWidth != null) {
      final bw = node.borderWidth! * fontSize;
      final stroke = parseColor(node.borderColor) ?? color;
      canvas.drawRect(
        Rect.fromLTRB(
          left + bw / 2,
          top + bw / 2,
          right - bw / 2,
          bottom - bw / 2,
        ),
        Paint()
          ..color = stroke
          ..style = PaintingStyle.stroke
          ..strokeWidth = bw,
      );
    }

    // Actuarial angle: top border + right border.
    if (hasActuarial && node.borderWidth != null) {
      final bw = node.borderWidth! * fontSize;
      final stroke = parseColor(node.borderColor) ?? color;
      final paint = Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = bw;
      canvas
        ..drawLine(
          Offset(left, top + bw / 2),
          Offset(right, top + bw / 2),
          paint,
        )
        ..drawLine(
          Offset(right - bw / 2, top),
          Offset(right - bw / 2, bottom),
          paint,
        );
    }

    // Strikes.
    final strikeColor = parseColor(node.strikeColor) ?? color;
    const strokeWEm = 0.046;
    final strikePaint = Paint()
      ..color = strikeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWEm * fontSize;
    if (node.notations.contains(EncloseNotation.updiagonalstrike)) {
      canvas.drawLine(Offset(left, bottom), Offset(right, top), strikePaint);
    }
    if (node.notations.contains(EncloseNotation.downdiagonalstrike)) {
      canvas.drawLine(Offset(left, top), Offset(right, bottom), strikePaint);
    }
    if (node.notations.contains(EncloseNotation.horizontalstrike)) {
      final y = baselineY - 0.25 * fontSize;
      canvas.drawLine(
        Offset(left, y),
        Offset(right, y),
        Paint()
          ..color = strikeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.08 * fontSize,
      );
    }

    // \phase: the Steinmetz angle.
    if (node.notations.contains(EncloseNotation.phase) &&
        node.phaseLineWidth != null) {
      final lw = node.phaseLineWidth! * fontSize;
      final h = (node.height + node.depth) * fontSize;
      final phasePaint = Paint()
        ..color = strikeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = lw;
      canvas
        ..drawLine(
          Offset(left + h / 2, top + lw / 2),
          Offset(left + lw / 2, bottom - lw / 2),
          phasePaint,
        )
        ..drawLine(
          Offset(left, bottom - lw / 2),
          Offset(right, bottom - lw / 2),
          phasePaint,
        );
    }
  }

  /// Returns the actual decoration shapes painted by [paintEncloseDecorations]
  /// in paint order, tagged with their visual [line].
  List<PaintedShape> encloseHitShapes(
    EncloseNode node,
    double x,
    double baselineY, {
    required int line,
  }) {
    final left = x;
    final right = x + node.width * _fontSize;
    final top = baselineY - node.height * _fontSize;
    final bottom = baselineY + node.depth * _fontSize;
    final bounds = Rect.fromLTRB(left, top, right, bottom);
    final hasBox = node.notations.contains(EncloseNotation.box);
    final hasActuarial = node.notations.contains(EncloseNotation.actuarial);
    final shapes = <PaintedShape>[];

    if (parseColor(node.backgroundColor) != null) {
      shapes.add(PaintedShape.fillRect(line: line, rect: bounds));
    }
    if (hasBox && node.borderWidth != null) {
      final bw = node.borderWidth! * _fontSize;
      shapes.add(
        PaintedShape.strokeRect(
          line: line,
          rect: Rect.fromLTRB(
            left + bw / 2,
            top + bw / 2,
            right - bw / 2,
            bottom - bw / 2,
          ),
          strokeWidth: bw,
        ),
      );
    }
    if (hasActuarial && node.borderWidth != null) {
      final bw = node.borderWidth! * _fontSize;
      shapes
        ..add(
          PaintedShape.strokeLine(
            line: line,
            start: Offset(left, top + bw / 2),
            end: Offset(right, top + bw / 2),
            strokeWidth: bw,
          ),
        )
        ..add(
          PaintedShape.strokeLine(
            line: line,
            start: Offset(right - bw / 2, top),
            end: Offset(right - bw / 2, bottom),
            strokeWidth: bw,
          ),
        );
    }

    const strikeWidthEm = 0.046;
    final strikeWidth = strikeWidthEm * _fontSize;
    if (node.notations.contains(EncloseNotation.updiagonalstrike)) {
      shapes.add(
        PaintedShape.strokeLine(
          line: line,
          start: Offset(left, bottom),
          end: Offset(right, top),
          strokeWidth: strikeWidth,
        ),
      );
    }
    if (node.notations.contains(EncloseNotation.downdiagonalstrike)) {
      shapes.add(
        PaintedShape.strokeLine(
          line: line,
          start: Offset(left, top),
          end: Offset(right, bottom),
          strokeWidth: strikeWidth,
        ),
      );
    }
    if (node.notations.contains(EncloseNotation.horizontalstrike)) {
      final y = baselineY - 0.25 * _fontSize;
      shapes.add(
        PaintedShape.strokeLine(
          line: line,
          start: Offset(left, y),
          end: Offset(right, y),
          strokeWidth: 0.08 * _fontSize,
        ),
      );
    }
    if (node.notations.contains(EncloseNotation.phase) &&
        node.phaseLineWidth != null) {
      final lw = node.phaseLineWidth! * _fontSize;
      final h = (node.height + node.depth) * _fontSize;
      shapes
        ..add(
          PaintedShape.strokeLine(
            line: line,
            start: Offset(left + h / 2, top + lw / 2),
            end: Offset(left + lw / 2, bottom - lw / 2),
            strokeWidth: lw,
          ),
        )
        ..add(
          PaintedShape.strokeLine(
            line: line,
            start: Offset(left, bottom - lw / 2),
            end: Offset(right, bottom - lw / 2),
            strokeWidth: lw,
          ),
        );
    }
    return shapes;
  }

  /// Returns the placeholder outline painted by [paintImage], including the
  /// square fallback used when [ImageNode.width] is non-positive.
  Rect? imagePaintRect(ImageNode node, double x, double baselineY) {
    final height = (node.height + node.depth) * _fontSize;
    final width = node.width > 0 ? node.width * _fontSize : height;
    if (width <= 0 || height <= 0) return null;
    return Rect.fromLTWH(x, baselineY - node.height * _fontSize, width, height);
  }

  /// Draws a placeholder outline for an `ImageNode`. Real async bitmap loading
  /// is out of scope; the box already carries the resolved em dimensions.
  void paintImage(
    Canvas canvas,
    ImageNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    final rect = imagePaintRect(node, x, baselineY);
    if (rect == null) return;
    canvas.drawRect(
      rect,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  /// Paints a run of text as one string, so that the platform shapes it.
  void paintTextRun(
    Canvas canvas,
    TextRunNode node,
    double x,
    double baselineY,
    Color color,
  ) {
    final tp = _textRunPainterFor(node, color);
    final ascent = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    tp.paint(canvas, Offset(x, baselineY - ascent));
  }

  /// Where [paintTextRun] puts the letters of [node] that have a source, with
  /// the run starting at [x].
  ///
  /// A few letters share one drawing: a Khmer or Javanese consonant is written
  /// below the one before it. Such letters divide its width evenly, so that
  /// each has a place for the caret.
  List<TextRunLetter> textRunLetters(TextRunNode node, double x, Color color) {
    final tp = _textRunPainterFor(node, color);
    final sources = node.sources;

    ({double left, double right, bool rtl})? extent(int first, int last) {
      final boxes = tp.getBoxesForSelection(
        TextSelection(
          baseOffset: sources[first].start,
          extentOffset: sources[last].end,
        ),
      );
      if (boxes.isEmpty) return null;
      var left = boxes.first.left;
      var right = boxes.first.right;
      for (final box in boxes.skip(1)) {
        if (box.left < left) left = box.left;
        if (box.right > right) right = box.right;
      }
      if (right - left < precisionErrorTolerance) return null;
      return (
        left: left,
        right: right,
        rtl: boxes.first.direction == TextDirection.rtl,
      );
    }

    final own = [for (var i = 0; i < sources.length; i++) extent(i, i)];
    final result = <TextRunLetter>[];
    void add(int i, double left, double right, {required bool rtl}) =>
        result.add(
          TextRunLetter(
            sourceId: sources[i].sourceId,
            left: x + left,
            right: x + right,
            rtl: rtl,
          ),
        );

    var i = 0;
    while (i < sources.length) {
      if (own[i] case (:var left, :var right, :final rtl)) {
        // A ligature such as Tamil க்ஷ reports all of itself for its first
        // letter; the next letter starts inside it.
        final next = i + 1 < sources.length ? own[i + 1] : null;
        if (next != null && next.rtl == rtl) {
          if (!rtl && next.left > left && next.left < right) right = next.left;
          if (rtl && next.right < right && next.right > left) left = next.right;
        }
        add(i, left, right, rtl: rtl);
        i++;
        continue;
      }
      var last = i;
      ({double left, double right, bool rtl})? shared;
      while (shared == null &&
          last + 1 < sources.length &&
          own[last + 1] == null) {
        shared = extent(i, ++last);
      }
      if (shared != null) {
        final (:left, :right, :rtl) = shared;
        final step = (right - left) / (last - i + 1);
        for (var j = 0; i <= last; i++, j++) {
          final start = rtl ? right - (j + 1) * step : left + j * step;
          add(i, start, start + step, rtl: rtl);
        }
      } else {
        // Nothing is drawn, for example for a zero-width space.
        final caret = tp
            .getOffsetForCaret(
              TextPosition(offset: sources[i].start),
              Rect.zero,
            )
            .dx;
        add(i, caret, caret, rtl: node.rtl);
        i++;
      }
    }
    return result;
  }

  /// Parses a CSS-ish color string into a [Color], or `null` when absent or
  /// unparseable (so the caller falls back to the inherited color).
  ///
  /// Supports `#rgb`, `#rrggbb`, `#rrggbbaa`, and a small set of named colors.
  static Color? parseColor(String? str) {
    if (str == null) {
      return null;
    }
    final s = str.trim();
    if (s.isEmpty) {
      return null;
    }
    if (s.startsWith('#')) {
      return _parseHex(s.substring(1));
    }
    return _namedColors[s.toLowerCase()];
  }

  static Color? _parseHex(String hex) {
    int? parse(String h) => int.tryParse(h, radix: 16);
    switch (hex.length) {
      case 3:
        final r = parse(hex[0]);
        final g = parse(hex[1]);
        final b = parse(hex[2]);
        if (r == null || g == null || b == null) {
          return null;
        }
        return Color.fromARGB(0xFF, r * 17, g * 17, b * 17);
      case 6:
        final v = parse(hex);
        if (v == null) {
          return null;
        }
        return Color(0xFF000000 | v);
      case 8:
        final v = parse(hex);
        if (v == null) {
          return null;
        }
        final rgb = v >> 8;
        final a = v & 0xFF;
        return Color((a << 24) | rgb);
      default:
        return null;
    }
  }

  static const Map<String, Color> _namedColors = <String, Color>{
    // `\phantom` builds its glyphs with the CSS colour `transparent`; without
    // this entry they fell back to the inherited colour and drew visibly.
    'transparent': Color(0x00000000),
    'black': Color(0xFF000000),
    'white': Color(0xFFFFFFFF),
    'red': Color(0xFFFF0000),
    'green': Color(0xFF008000),
    'blue': Color(0xFF0000FF),
    'yellow': Color(0xFFFFFF00),
    'cyan': Color(0xFF00FFFF),
    'magenta': Color(0xFFFF00FF),
    'gray': Color(0xFF808080),
    'grey': Color(0xFF808080),
    'orange': Color(0xFFFFA500),
    'purple': Color(0xFF800080),
    'pink': Color(0xFFFFC0CB),
    'brown': Color(0xFFA52A2A),
  };
}

/// The place of one letter within a painted run of text, in local x pixels.
@immutable
final class TextRunLetter {
  /// Creates the place of a letter.
  const TextRunLetter({
    required this.sourceId,
    required this.left,
    required this.right,
    required this.rtl,
  });

  /// The source tag the letter was lowered with.
  final Object sourceId;

  /// The left edge.
  final double left;

  /// The right edge.
  final double right;

  /// Whether the letter reads from right to left.
  final bool rtl;
}

/// Cache key for a laid-out glyph or text run [TextPainter].
@immutable
class _GlyphKey {
  const _GlyphKey({
    required this.text,
    required this.fontName,
    required this.variant,
    required this.sizePx,
    required this.colorValue,
    this.runDirection,
  });

  final String text;
  final String fontName;
  final KatexFontVariant variant;
  final double sizePx;
  final int colorValue;

  /// The direction of a text run, or null for a single glyph.
  final TextDirection? runDirection;

  @override
  bool operator ==(Object other) =>
      other is _GlyphKey &&
      other.text == text &&
      other.fontName == fontName &&
      other.variant == variant &&
      other.sizePx == sizePx &&
      other.colorValue == colorValue &&
      other.runDirection == runDirection;

  @override
  int get hashCode =>
      Object.hash(text, fontName, variant, sizePx, colorValue, runDirection);
}
