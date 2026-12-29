import 'package:checks/checks.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/src/render/font_mapping.dart';
import 'package:katex_layout/katex_layout.dart';

void main() {
  test('textStyleFor selects the bundled per-file font family', () {
    const font = KatexFont(KatexFontFamily.main, KatexFontVariant.italic);
    final style = textStyleFor(font, 24);

    check(style.fontFamily)
        .equals('packages/flutter_math_editor/KaTeX_Main-Italic');
    check(style.fontSize).equals(24);
    check(style.height).equals(1);
    check(katexFlutterPackage).equals('flutter_math_editor');
  });

  test('textStyleFor never requests synthesized italic or bold', () {
    const font = KatexFont(KatexFontFamily.main, KatexFontVariant.boldItalic);
    final style = textStyleFor(font, 18);

    check(style.fontStyle).equals(FontStyle.normal);
    check(style.fontWeight).equals(FontWeight.w400);
  });
}
