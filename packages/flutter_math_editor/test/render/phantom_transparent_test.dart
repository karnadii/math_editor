import 'package:checks/checks.dart';
import 'package:flutter_math_editor/src/render/box_painter.dart'
    show MathBoxPainter;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the CSS colour transparent parses to a fully transparent colour', () {
    // \phantom builds glyphs with `transparent`; an unparsed value fell back to
    // the inherited colour and drew the "invisible" placeholder glyph.
    final color = MathBoxPainter.parseColor('transparent');
    check(color).isNotNull();
    check(color!.a).equals(0);
  });
}
