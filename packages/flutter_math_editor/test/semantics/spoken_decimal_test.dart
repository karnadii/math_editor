/// Spoken math follows the configured decimal separator.
///
/// The AST keeps its canonical `.`, so only the wording changes: the default
/// says "point", a comma separator says "comma", and both stay overridable.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

final class _CustomDecimal extends SpokenMathStrings {
  const _CustomDecimal();

  @override
  String decimalComma(String whole, String fraction) =>
      '$whole COMMA $fraction';
}

void main() {
  const dot = SpokenMath();
  const comma = SpokenMath(decimalSeparator: MathDecimalSeparator.comma);

  group('wording', () {
    test('the default speaks point', () {
      check(dot.verbalize(LatexCodec.decode('3.14'))).equals('3 point 1 4');
      check(const SpokenMathStrings().decimal('3', '14')).equals('3 point 1 4');
    });

    test('a comma separator speaks comma', () {
      check(comma.verbalize(LatexCodec.decode('3.14'))).equals('3 comma 1 4');
      check(const SpokenMathStrings().decimalComma('3', '14'))
          .equals('3 comma 1 4');
    });

    test('the comma wording stays overridable', () {
      const custom = SpokenMath(
        strings: _CustomDecimal(),
        decimalSeparator: MathDecimalSeparator.comma,
      );
      check(custom.verbalize(LatexCodec.decode('3.14'))).equals('3 COMMA 14');
    });

    test('the separator does not rewrite the document', () {
      final document = LatexCodec.decode('3.14');
      comma.verbalize(document);
      check(document.toLatex()).equals('3.14');
      check((document.root.children[1] as SymbolNode).value).equals('.');
    });

    test('a literal comma stays a separate punctuation token', () {
      check(dot.verbalize(LatexCodec.decode('3,14'))).equals('3 , 14');
    });
  });

  group('selection offsets', () {
    test('caret offsets stay ordered and inside the comma phrase', () {
      final document = LatexCodec.decode('3.14');
      final value = comma.verbalize(document);
      check(value).equals('3 comma 1 4');
      final offsets = comma.caretOffsets(document, value);
      final anchors = <int>[
        for (var offset = 0; offset <= 4; offset++)
          offsets[MathPosition(offset: offset)]!,
      ];
      check(anchors.first).equals(0);
      for (var i = 1; i < anchors.length; i++) {
        check(
          anchors[i] >= anchors[i - 1],
          because: 'anchors $anchors are non-decreasing',
        ).isTrue;
      }
      for (final anchor in anchors) {
        check(anchor >= 0 && anchor <= value.length).isTrue;
      }
      // The caret after the whole part is anchored before the separator word.
      check(anchors[1]).equals(1);
      // The caret after the fraction's first digit lands after that digit.
      check(anchors[3]).equals(value.indexOf('1') + 1);
      check(anchors[4]).equals(value.length);
    });

    test('the dot phrase anchors the same way', () {
      final document = LatexCodec.decode('3.14');
      final value = dot.verbalize(document);
      final offsets = dot.caretOffsets(document, value);
      check(offsets[MathPosition(offset: 1)]).equals(1);
      check(offsets[MathPosition(offset: 3)]).equals(value.indexOf('1') + 1);
    });
  });
}
