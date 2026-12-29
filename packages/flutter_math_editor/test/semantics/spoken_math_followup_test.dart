import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

String speak(String latex) =>
    const SpokenMath().verbalize(LatexCodec.decode(latex));

final class _CustomLimitsAndDecimals extends SpokenMathStrings {
  const _CustomLimitsAndDecimals();

  @override
  String bigOperatorLowerOnly(String name, String lower) => '$name FROM $lower';

  @override
  String limitApproaches(String variable, String target) =>
      'LIMIT $variable -> $target';

  @override
  String decimal(String whole, String fraction) => '$whole DOT $fraction';

  @override
  String matrix(String environment, List<List<String>> rows) =>
      '$environment ${rows.map((r) => r.join('|')).join('/')}';
}

final class _OtherCustomStrings extends SpokenMathStrings {
  const _OtherCustomStrings();

  @override
  String get empty => 'blank';
}

void main() {
  group('one-sided big-operator limits', () {
    test(r'\lim with only a lower limit reads as approaches', () {
      check(speak(r'\lim_{x\to 0}')).equals('limit as x approaches 0 of');
    });

    test('sum, integral and product with only a lower limit', () {
      check(speak(r'\sum_{i=1}')).equals('sum from i equals 1 of');
      check(speak(r'\int_{0}')).equals('integral from 0 of');
      check(speak(r'\prod_{k}')).equals('product from k of');
    });

    test('upper-only limits stay correct', () {
      check(speak(r'\sum^{n}')).equals('sum to n of');
      check(speak(r'\lim^{n}')).equals('limit to n of');
    });

    test('two-sided limits stay correct', () {
      check(speak(r'\sum_{i=1}^{n}')).equals('sum from i equals 1 to n of');
      check(speak(r'\lim_{x\to 0}^{n}'))
          .equals('limit as x approaches 0 to n of');
    });

    test('an empty one-sided limit has no dangling words', () {
      for (final latex in <String>[r'\sum^{}', r'\sum_{}']) {
        final value = speak(latex);
        check(value.contains('  '), because: '$latex => "$value"').isFalse;
        check(value.contains('to  of'), because: '$latex => "$value"').isFalse;
      }
    });

    test('new limit and decimal strings are overridable', () {
      const spoken = SpokenMath(strings: _CustomLimitsAndDecimals());
      check(spoken.verbalize(LatexCodec.decode(r'\sum_{i=1}')))
          .equals('sum FROM i equals 1');
      check(spoken.verbalize(LatexCodec.decode(r'\lim_{x\to 0}')))
          .equals('LIMIT x -> 0');
      check(spoken.verbalize(LatexCodec.decode('3.14'))).equals('3 DOT 14');
    });
  });

  group('decimal numbers', () {
    test('3.14 reads as three point one four', () {
      check(speak('3.14')).equals('3 point 1 4');
    });

    test('decimals with longer fractions', () {
      check(speak('12.345')).equals('12 point 3 4 5');
    });
  });

  group('matrix announcements', () {
    const matrixLatex = r'\begin{pmatrix}a&b\\c&d\end{pmatrix}';

    test('the default wording labels every row', () {
      const strings = SpokenMathStrings();
      check(
        strings.matrix('matrix', [
          ['a', 'b'],
          ['c'],
        ]),
      ).equals('matrix, row 1: a, b; row 2: c; end matrix');
    });

    test('other customizations retain the default row-aware announcement', () {
      const spoken = SpokenMath(strings: _OtherCustomStrings());
      check(spoken.verbalize(LatexCodec.decode(matrixLatex)))
          .equals('matrix, row 1: a, b; row 2: c, d; end matrix');
      check(spoken.verbalize(const MathDocument())).equals('blank');
    });
  });

  group('matrix row separators', () {
    test('rows are labelled and separated', () {
      check(speak(r'\begin{pmatrix}a&b\\c&d\end{pmatrix}'))
          .equals('matrix, row 1: a, b; row 2: c, d; end matrix');
    });

    test('matrix strings are overridable', () {
      const spoken = SpokenMath(strings: _CustomLimitsAndDecimals());
      check(
        spoken.verbalize(
          LatexCodec.decode(r'\begin{pmatrix}a&b\\c&d\end{pmatrix}'),
        ),
      ).equals('matrix a|b/c|d');
    });
  });

  group('whitespace hygiene', () {
    final documents = <String>[
      for (final op in <String>[r'\sum', r'\int', r'\prod', r'\lim'])
        for (final lower in <String>['', r'_{i=1}', r'_{}'])
          for (final upper in <String>['', r'^{n}', r'^{}']) '$op$lower$upper',
      '3.14',
      '12.345 + 3.14',
      r'\frac{}{b}',
      r'\frac{3.14}{x^2}',
      r'\sqrt{\frac{1.5}{2.5}}',
      r'x_i^2 + \sum_{i=1}^{n} \frac{a}{b}',
      r'\left(\frac{a}{b}\right) + |x|',
      r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      r'\begin{matrix}3.14\\x\end{matrix}',
      r'\lim_{x\to 0} + 3.14',
    ];

    test('a fuzz of documents never contains doubled spaces', () {
      for (final latex in documents) {
        final value = speak(latex);
        check(
          value.contains('  '),
          because: 'latex: $latex => "$value"',
        ).isFalse;
      }
    });
  });
}
