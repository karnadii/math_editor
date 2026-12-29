/// Actual painted leaf geometry used to disambiguate overlapping visual lines.
///
/// Shapes are recorded in paint order. Unlike a box frame, an SVG path or a
/// thin enclosure stroke owns only the pixels it paints, so a small earlier
/// line cannot steal a pointer that lands on a later painted stroke.
library;

import 'dart:ui' show Offset, Path, PathFillType, Rect;

/// One filled painted shape in render-local coordinates.
final class PaintedShape {
  PaintedShape._({
    required this.line,
    required this._path,
    required this.bounds,
  });

  /// Creates a filled rectangle on [line].
  factory PaintedShape.fillRect({required int line, required Rect rect}) =>
      PaintedShape._(line: line, path: Path()..addRect(rect), bounds: rect);

  /// Creates a filled path on [line].
  factory PaintedShape.fillPath({required int line, required Path path}) =>
      PaintedShape._(line: line, path: path, bounds: path.getBounds());

  /// Creates the filled area of a rectangular stroke on [line].
  factory PaintedShape.strokeRect({
    required int line,
    required Rect rect,
    required double strokeWidth,
  }) {
    final radius = strokeWidth / 2;
    final outer = rect.inflate(radius);
    final inner = rect.inflate(-radius);
    final path = Path()..addRect(outer);
    if (!inner.isEmpty) {
      path
        ..addRect(inner)
        ..fillType = PathFillType.evenOdd;
    }
    return PaintedShape._(line: line, path: path, bounds: outer);
  }

  /// Creates the filled butt-capped area of a line stroke on [line].
  factory PaintedShape.strokeLine({
    required int line,
    required Offset start,
    required Offset end,
    required double strokeWidth,
  }) {
    final delta = end - start;
    final length = delta.distance;
    if (length == 0 || strokeWidth <= 0) {
      return PaintedShape._(
        line: line,
        path: Path(),
        bounds: Rect.fromCenter(center: start, width: 0, height: 0),
      );
    }
    final normal =
        Offset(-delta.dy / length, delta.dx / length) * (strokeWidth / 2);
    final path = Path()
      ..addPolygon(<Offset>[
        start + normal,
        end + normal,
        end - normal,
        start - normal,
      ], true);
    return PaintedShape._(line: line, path: path, bounds: path.getBounds());
  }

  /// Visual line that painted this shape.
  final int line;

  /// Tight bounds used to reject points before testing the path.
  final Rect bounds;

  final Path _path;

  /// Whether [point] lies inside this painted shape.
  bool contains(Offset point) =>
      bounds.contains(point) && _path.contains(point);
}
