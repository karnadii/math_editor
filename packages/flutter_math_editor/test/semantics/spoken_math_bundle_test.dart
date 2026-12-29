/// Localized spoken math through translation bundles.
///
/// The bundle wording below is deliberately artificial (marker words like
/// `PLUSDE`) — these tests prove routing through the bundle, not German
/// quality.
library;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart' show Key, ValueKey;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;
import 'package:math_editor_core/math_editor_core.dart';

String speak(String latex, {SpokenMath? spoken}) =>
    (spoken ?? const SpokenMath()).verbalize(LatexCodec.decode(latex));

/// A partial test locale: only some keys, the rest must fall back.
const _testBundle = <String, Object?>{
  'squared': '{base} zum Quadrat',
  'cubed': '{base} hoch drei',
  'toThePower': '{base} hoch {power}, fertig',
  'sub': '{base} tief {index}',
  'simpleFraction': '{numerator} durch {denominator}',
  'decimal': '{whole} Punkt {digits}',
  'decimalComma': '{whole} Komma {digits}',
  'inNumerator': 'im Zähler',
  'inDenominator': 'im Nenner',
  'inExponent': 'im Exponenten',
  'startOfContainer': 'Anfang',
  'endOfContainer': 'Ende',
  'beforeToken': 'vor {token}',
  'symbol:+': 'PLUSDE',
  'symbol:=': 'GLEICHDE',
  r'operator:\sum': 'SUMMEDE',
  'bigOperatorLowerOnly': '{name} ab {lower} von',
  'matrix_row': 'Zeile {n}: {cells};',
  'matrix_end': 'Ende Matrix',
  'matrix_env_matrix': 'MatrixDE',
  'prime': 'PRIMEDE',
  'degrees': '{base} GradDE',
};

void main() {
  final localized = SpokenMath(
    strings: LocalizedSpokenMathStrings(_testBundle),
  );

  group('localized phrases (fraction, script, decimal)', () {
    test('simple fraction uses the bundle template', () {
      check(speak(r'\frac{a}{b}', spoken: localized)).equals('a durch b');
    });

    test('scripts use squared/subjected templates', () {
      check(speak(r'x^2', spoken: localized)).equals('x zum Quadrat');
      check(speak(r'x^3', spoken: localized)).equals('x hoch drei');
      check(speak(r'x^4', spoken: localized)).equals('x hoch 4, fertig');
      check(speak(r'x_i', spoken: localized)).equals('x tief i');
    });

    test('decimal wording follows the bundle per separator', () {
      check(speak('3.14', spoken: localized)).equals('3 Punkt 1 4');
      final comma = SpokenMath(
        strings: LocalizedSpokenMathStrings(_testBundle),
        decimalSeparator: MathDecimalSeparator.comma,
      );
      check(speak('3.14', spoken: comma)).equals('3 Komma 1 4');
    });

    test('symbol and operator names resolve through the bundle', () {
      check(speak(r'a+b', spoken: localized)).equals('a PLUSDE b');
      check(speak(r'\sum_{i=1}', spoken: localized))
          .equals('SUMMEDE ab i GLEICHDE 1 von');
    });

    test('prime and degrees words localize', () {
      check(speak(r"x'", spoken: localized)).equals('x PRIMEDE');
      check(speak(r'90^{\circ}', spoken: localized)).equals('90 GradDE');
    });
  });

  group('localized caret context (matrix row included)', () {
    test('container phrases come from the bundle', () {
      final document = LatexCodec.decode(r'\frac{ab}{c}');
      final fraction = document.root.children.single;
      final announcement = localized.caretAnnouncement(
        document,
        MathPosition(slotPath: [SlotSegment(fraction.id, 0)], offset: 0),
      );
      check(announcement).equals('im Zähler, Anfang');
    });

    // The whole-announcement `matrix` template
    // wins over row fragments through the row-aware path.
    test('a whole matrix template wins over row fragments', () {
      final strings = LocalizedSpokenMathStrings({
        'matrix': '{environment} FLAT {cells}',
        'matrix_row': 'ROW {n}: {cells};',
        'matrix_env_matrix': 'MatrixDE',
      });
      check(
        speak(
          r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
          spoken: SpokenMath(strings: strings),
        ),
      ).equals('MatrixDE FLAT a, b, c, d');
    });

    test('matrix rows use bundle fragments and environment word', () {
      check(speak(r'\begin{pmatrix}a&b\\c&d\end{pmatrix}', spoken: localized))
          .equals('MatrixDE, Zeile 1: a, b; Zeile 2: c, d; Ende Matrix');
    });

    test('beforeToken template fills the following token', () {
      final document = LatexCodec.decode(r'\frac{ab}{c}');
      final fraction = document.root.children.single;
      final announcement = localized.caretAnnouncement(
        document,
        MathPosition(slotPath: [SlotSegment(fraction.id, 0)], offset: 1),
      );
      check(announcement).equals('im Zähler, vor b');
    });
  });

  group('fallback behaviour', () {
    test('missing keys keep the English wording', () {
      // squareRoot is not in the test bundle.
      check(speak(r'\sqrt{x}', spoken: localized))
          .equals('square root of x, end root');
      check(speak(r'a-b', spoken: localized)).equals('a minus b');
    });

    test('an empty bundle speaks exactly like the default strings', () {
      final empty = SpokenMath(
        strings: LocalizedSpokenMathStrings(const <String, Object?>{}),
      );
      for (final latex in <String>[
        r'\frac{a+b}{c}',
        r'x^2 + y_i',
        r'\sqrt{x} + \sum_{i=1}^{n} i',
        r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
        r'\lim_{x\to0} f(x)',
        '3.14',
        r'\begin{cases}x&x>0\\-x&x\le0\end{cases}',
      ]) {
        check(speak(latex, spoken: empty), because: latex).equals(speak(latex));
      }
    });

    test('unknown placeholders are left visible', () {
      final strings = LocalizedSpokenMathStrings({
        'squared': '{base} mal {oops}',
      });
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x mal {oops}');
    });
  });

  group('bundle loading', () {
    test('fromJson reads a JSON object and ignores ARB metadata', () {
      final strings = LocalizedSpokenMathStrings.fromJson(
        '{"@locale": "de", "@squared": {"description": "x"},'
        ' "squared": "{base} zum Quadrat", "count": 3}',
      );
      check(strings.bundle).deepEquals({'squared': '{base} zum Quadrat'});
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x zum Quadrat');
    });

    test('fromJson tolerates garbage as the empty bundle', () {
      final strings = LocalizedSpokenMathStrings.fromJson('not json');
      check(strings.bundle).isEmpty;
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x squared');
    });

    test('constructor drops @ keys and non-string values', () {
      final strings = LocalizedSpokenMathStrings({
        '@foo': 'bar',
        'squared': '{base} Q',
        'empty': 42,
      });
      check(strings.bundle).deepEquals({'squared': '{base} Q'});
    });
  });

  group('locale resolution', () {
    final bundles = <String, Map<String, Object?>>{
      'de': {'squared': '{base} zum Quadrat'},
      'de-AT': {'squared': '{base} QuadratAT'},
      'en': {'squared': '{base} squaredEN'},
    };

    test('exact regional tag wins over the language bundle', () {
      final strings = LocalizedSpokenMathStrings.resolve('de-AT', bundles);
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x QuadratAT');
    });

    test('unknown region falls back to the language bundle', () {
      final strings = LocalizedSpokenMathStrings.resolve('de-CH', bundles);
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x zum Quadrat');
    });

    test('underscore spellings normalize', () {
      final strings = LocalizedSpokenMathStrings.resolve('de_at', bundles);
      check(speak(r'x^2', spoken: SpokenMath(strings: strings)))
          .equals('x QuadratAT');
    });

    // Three-part tags stay distinct and the
    // en fallback is deterministic regardless of map order.
    test('script subtags distinguish three-part tags', () {
      final bundles = {
        'zh-Hans-CN': {'squared': '{base} CN'},
        'zh-Hans-TW': {'squared': '{base} TW'},
      };
      // Both directions: under the old 2-subtag normalization both keys
      // collapsed to zh-HANS, so only one direction could pass by luck.
      check(
        speak(
          r'x^2',
          spoken: SpokenMath(
            strings: LocalizedSpokenMathStrings.resolve('zh-Hans-TW', bundles),
          ),
        ),
      ).equals('x TW');
      check(
        speak(
          r'x^2',
          spoken: SpokenMath(
            strings: LocalizedSpokenMathStrings.resolve('zh-Hans-CN', bundles),
          ),
        ),
      ).equals('x CN');
    });

    test('en-* only fallback picks the first variant deterministically', () {
      final strings = LocalizedSpokenMathStrings.resolve('fr-FR', {
        'en-US': {'squared': '{base} US'},
        'en-GB': {'squared': '{base} GB'},
        'en-AU': {'squared': '{base} AU'},
      });
      check(speak(r'x^2', spoken: SpokenMath(strings: strings))).equals('x AU');
    });

    test('en bundle wins over en-* variants deterministically', () {
      final strings = LocalizedSpokenMathStrings.resolve('fr-FR', {
        'en-GB': {'squared': '{base} GB'},
        'en': {'squared': '{base} EN'},
      });
      check(speak(r'x^2', spoken: SpokenMath(strings: strings))).equals('x EN');
    });

    test('unknown language falls back to the en bundle, then English', () {
      final withEnglish = LocalizedSpokenMathStrings.resolve('fr-FR', bundles);
      check(speak(r'x^2', spoken: SpokenMath(strings: withEnglish)))
          .equals('x squaredEN');

      final withoutEnglish = LocalizedSpokenMathStrings.resolve('fr-FR', {
        'de': bundles['de']!,
      });
      check(speak(r'x^2', spoken: SpokenMath(strings: withoutEnglish)))
          .equals('x squared');
    });
  });

  group('host injection through MathField', () {
    testWidgets('widget spokenMath carries the bundle wording', (tester) async {
      final controller = MathEditingController(initialLatex: r'\frac{a}{b}');
      await tester.pumpWidget(
        MaterialApp(
          home: MathField(
            key: const Key('bundle_field'),
            controller: controller,
            spokenMath: SpokenMathConfig(
              strings: LocalizedSpokenMathStrings(_testBundle),
            ),
          ),
        ),
      );
      final value = tester
          .getSemantics(
            find.byKey(const ValueKey<String>('math-field-semantics')),
          )
          .getSemanticsData()
          .value;
      check(value).equals('a durch b');
    });
  });
}
