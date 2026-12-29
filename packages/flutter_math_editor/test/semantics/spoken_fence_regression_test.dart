/// Speech must not erase mathematical operators —
/// floor/ceiling fences, integral arity, half-open interval fences, and
/// nested flat parentheses all keep their distinctions, localized through
/// the existing bundle hooks.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

String speak(String latex, {SpokenMath? spoken}) =>
    (spoken ?? const SpokenMath()).verbalize(LatexCodec.decode(latex));

final class _FloorStrings extends SpokenMathStrings {
  const _FloorStrings();

  @override
  String floor(String body) => 'FLOORX $body ENDX';

  @override
  String ceiling(String body) => 'CEILX $body ENDX';
}

void main() {
  test('speech distinguishes adjacent factorials and degree units', () {
    check(speak('3!!')).equals('3 double factorial');
    check(speak('3!')).equals('3 factorial');
    check(speak(r'90\degree')).equals(speak(r'90^{\circ}'));
  });

  group('floor and ceiling fences', () {
    test('stretched floor/ceiling speak their names', () {
      check(speak(r'\left\lfloor2.9\right\rfloor'))
          .equals('floor of 2 point 9, end floor');
      check(speak(r'\left\lceil2.9\right\rceil'))
          .equals('ceiling of 2 point 9, end ceiling');
      check(speak('2.9')).equals('2 point 9');
    });

    test('flat floor/ceiling symbols speak their names', () {
      check(speak(r'\lfloor2.9\rfloor'))
          .equals('floor of 2 point 9, end floor');
      check(speak(r'\lceil2.9\rceil'))
          .equals('ceiling of 2 point 9, end ceiling');
    });

    test('floor and ceiling phrases are overridable strings', () {
      const spoken = SpokenMath(strings: _FloorStrings());
      check(speak(r'\left\lfloor2.9\right\rfloor', spoken: spoken))
          .equals('FLOORX 2 point 9 ENDX');
      check(speak(r'\left\lceil2.9\right\rceil', spoken: spoken))
          .equals('CEILX 2 point 9 ENDX');
    });
  });

  group('integral arity', () {
    test('single, double, triple and contour integrals differ', () {
      check(speak(r'\int x')).equals('integral x');
      check(speak(r'\iint x')).equals('double integral x');
      check(speak(r'\iiint x')).equals('triple integral x');
      check(speak(r'\oint x')).equals('contour integral x');
    });
  });

  group('interval fences', () {
    test('half-open pairs speak both actual fences', () {
      final openClosed = speak(r'\left(0,1\right]');
      check(openClosed).contains('open parenthesis');
      check(openClosed).contains('close bracket');

      final closedOpen = speak(r'\left[0,1\right)');
      check(closedOpen).contains('open bracket');
      check(closedOpen).contains('close parenthesis');

      check(speak(r'\left(0,1\right)'))
          .equals('open parenthesis 0 , 1 close parenthesis');
      check(speak(r'\left[0,1\right]'))
          .equals('open bracket 0 , 1 close bracket');
    });
  });

  group('nested flat parentheses', () {
    test('fences pair by depth, leaving no literal punctuation', () {
      final spoken = speak('((x+1)*2)^2');
      check(spoken).equals(
        'open parenthesis open parenthesis x plus 1 close parenthesis '
        'times 2 close parenthesis squared',
      );
      check(spoken.contains('(')).isFalse;
      check(spoken.contains(')')).isFalse;
    });
  });

  group('localized fence and operator words', () {
    test('bundle floor template and operator names win', () {
      final spoken = SpokenMath(
        strings: LocalizedSpokenMathStrings({
          'floor': 'BODEN {body} FERTIG',
          r'operator:\iint': 'DOPPELDE',
        }),
      );
      check(speak(r'\left\lfloor2.9\right\rfloor', spoken: spoken))
          .equals('BODEN 2 point 9 FERTIG');
      check(speak(r'\iint x', spoken: spoken)).equals('DOPPELDE x');
    });

    test('bundle symbol keys localize individual fence words', () {
      final spoken = SpokenMath(
        strings: LocalizedSpokenMathStrings({
          r'symbol:\lfloor': 'BODENOFFEN',
          r'symbol:\rfloor': 'BODENZU',
          r'symbol:]': 'ZUMACHER',
        }),
      );
      check(speak(r'\left\lfloor2.9\right\rfloor', spoken: spoken))
          .equals('BODENOFFEN 2 point 9, BODENZU');
      check(speak(r'\left(0,1\right]', spoken: spoken)).contains('ZUMACHER');
    });
  });
}
