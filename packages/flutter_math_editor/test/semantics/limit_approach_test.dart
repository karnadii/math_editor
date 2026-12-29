import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

String speak(String latex) =>
    const SpokenMath().verbalize(LatexCodec.decode(latex));

/// Receives the variable and target as separate AST-derived arguments.
final class _LocalizedLimits extends SpokenMathStrings {
  const _LocalizedLimits();

  @override
  String limitApproaches(String variable, String target) =>
      'LIMITE [$variable] VERS [$target] DE';

  @override
  String limitFromRight(String target) => '$target PAR DROITE';

  @override
  String limitFromLeft(String target) => '$target PAR GAUCHE';

  @override
  String bigOperatorLowerOnly(String name, String lower) =>
      '$name DEPUIS [$lower]';
}

void main() {
  group('structural limit approach', () {
    test(r'\lim_{x\to 0^+} reads from the right', () {
      check(speak(r'\lim_{x\to 0^+}'))
          .equals('limit as x approaches 0 from the right of');
    });

    test(r'\lim_{x\to 0^-} reads from the left', () {
      check(speak(r'\lim_{x\to 0^-}'))
          .equals('limit as x approaches 0 from the left of');
    });

    test(r'\lim_{x\to\infty} reads approaches infinity', () {
      check(speak(r'\lim_{x\to\infty}'))
          .equals('limit as x approaches infinity of');
    });

    test(r'\lim_{n\to\infty} keeps the structured variable', () {
      check(speak(r'\lim_{n\to\infty}'))
          .equals('limit as n approaches infinity of');
    });

    test(r'\lim_{x\in S} uses the generic lower-only phrase', () {
      check(speak(r'\lim_{x\in S}')).equals('limit from x in S of');
    });

    test(r'\lim_{n} with no relation uses the generic phrase', () {
      check(speak(r'\lim_{n}')).equals('limit from n of');
    });

    test('other approach arrows are recognised', () {
      for (final arrow in <String>[
        r'\rightarrow',
        r'\longrightarrow',
        r'\nearrow',
        r'\searrow',
      ]) {
        check(speak(r'\lim_{x' + arrow + r' 0}'))
            .equals('limit as x approaches 0 of');
      }
    });

    test('a two-sided limit with a one-sided target has no garbage', () {
      final value = speak(r'\lim_{x\to 0^+}^{n}');
      check(value.contains('to the power plus')).isFalse;
      check(value.contains('  ')).isFalse;
    });

    test('localized hooks receive structured variable and target parts', () {
      const spoken = SpokenMath(strings: _LocalizedLimits());
      check(spoken.verbalize(LatexCodec.decode(r'\lim_{x\to 0^+}')))
          .equals('LIMITE [x] VERS [0 PAR DROITE] DE');
      check(spoken.verbalize(LatexCodec.decode(r'\lim_{n\to\infty}')))
          .equals('LIMITE [n] VERS [infinity] DE');
      check(spoken.verbalize(LatexCodec.decode(r'\lim_{n}')))
          .equals('limit DEPUIS [n]');
    });
  });
}
