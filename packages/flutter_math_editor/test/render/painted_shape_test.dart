import 'dart:ui' show Offset, Path, Rect;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/src/render/box_painter.dart';
import 'package:flutter_math_editor/src/render/painted_shape.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart' show ImageNode, RuleNode;

void main() {
  test('painted stroke geometry owns the stroke, not the whole box', () {
    final rect = Rect.fromLTWH(10, 10, 40, 20);
    final border = PaintedShape.strokeRect(line: 1, rect: rect, strokeWidth: 2);
    check(border.contains(const Offset(10, 20))).isTrue;
    check(border.contains(const Offset(30, 20))).isFalse;

    final line = PaintedShape.strokeLine(
      line: 1,
      start: const Offset(0, 0),
      end: const Offset(20, 0),
      strokeWidth: 2,
    );
    check(line.contains(const Offset(10, 0.5))).isTrue;
    check(line.contains(const Offset(10, 2))).isFalse;
  });

  test('painted fill paths use their actual path', () {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(10, 0)
      ..lineTo(0, 10)
      ..close();
    final shape = PaintedShape.fillPath(line: 1, path: path);
    check(shape.contains(const Offset(1, 1))).isTrue;
    check(shape.contains(const Offset(9, 9))).isFalse;
  });

  test('dashed rule geometry owns dashes but not their gaps', () {
    final painter = MathBoxPainter(20);
    const rule = RuleNode(width: 6, height: 0.1, isDashed: true);
    final shapes = painter.ruleHitShapes(rule, 0, 20, line: 1);
    check(shapes).isNotEmpty;
    check(shapes.any((shape) => shape.contains(const Offset(3, 19)))).isTrue;
    check(shapes.any((shape) => shape.contains(const Offset(9, 19)))).isFalse;
  });

  test('image hit geometry uses the painted square fallback width', () {
    final painter = MathBoxPainter(20);
    const image = ImageNode(src: 'image.png', alt: '', width: 0, height: 0.9);
    final rect = painter.imagePaintRect(image, 10, 20);
    check(rect).equals(Rect.fromLTWH(10, 2, 18, 18));
  });
}
