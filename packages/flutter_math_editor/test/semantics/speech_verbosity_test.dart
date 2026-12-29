/// Speech verbosity levels, pronunciation map, and SSML export.
library;

import 'package:checks/checks.dart';
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

String _speak(
  String latex, {
  SpokenMathVerbosity verbosity = SpokenMathVerbosity.normal,
  Map<String, String> pronunciations = const <String, String>{},
  SpokenMathStrings? strings,
}) => SpokenMath(
  verbosity: verbosity,
  pronunciations: pronunciations,
  strings: strings ?? SpokenMathStrings.english(),
).verbalize(LatexCodec.decode(latex));

final class _PlainStrings extends SpokenMathStrings {
  const _PlainStrings();

  @override
  String simpleFraction(String numerator, String denominator) =>
      '$numerator sur $denominator';
}

void main() {
  group('verbosity defaults to today\'s normal phrasing', () {
    test('normal is byte-identical to the default verbalizer', () {
      for (final latex in <String>[
        r'\frac{x+1}{y+z}',
        r'x^{12}',
        r'\sqrt{x+1}',
        r'|x+1|',
        r'(x+1)^2',
        r'\sum_{i=0}^{n} i',
      ]) {
        check(_speak(latex))
            .equals(const SpokenMath().verbalize(LatexCodec.decode(latex)));
      }
    });
  });

  group('brief verbosity drops end markers and container words', () {
    const brief = SpokenMathVerbosity.brief;

    test('complex fractions use the simple "over" phrasing', () {
      check(_speak(r'\frac{x+1}{y+z}', verbosity: brief))
          .equals('x plus 1 over y plus z');
    });

    test('powers drop the end-power marker', () {
      check(_speak(r'x^{12}', verbosity: brief)).equals('x to the power 12');
    });

    test('roots drop the end-root marker', () {
      check(_speak(r'\sqrt{x+1}', verbosity: brief))
          .equals('square root of x plus 1');
      check(_speak(r'\sqrt[3]{x+1}', verbosity: brief))
          .equals('cube root of x plus 1');
      check(_speak(r'\sqrt[n]{x}', verbosity: brief)).equals('n root of x');
    });

    test('absolute value drops the closing marker', () {
      check(_speak(r'|x+1|', verbosity: brief))
          .equals('absolute value of x plus 1');
    });

    test('parentheses drop the closing word', () {
      check(_speak(r'(x+1)', verbosity: brief))
          .equals('open parenthesis x plus 1');
    });

    test('squared stays short in brief mode', () {
      check(_speak(r'x^2', verbosity: brief)).equals('x squared');
    });
  });

  group('verbose verbosity names every boundary', () {
    const verbose = SpokenMathVerbosity.verbose;

    test('simple fractions gain fraction markers', () {
      check(_speak(r'\frac{a}{b}', verbosity: verbose))
          .equals('fraction, a, over b, end fraction');
    });

    test('squared and cubed gain an end-power marker', () {
      check(_speak(r'x^2', verbosity: verbose)).equals('x squared, end power');
      check(_speak(r'x^3', verbosity: verbose)).equals('x cubed, end power');
    });

    test('square root names the end square root', () {
      check(_speak(r'\sqrt{x}', verbosity: verbose))
          .equals('square root of x, end square root');
      check(_speak(r'\sqrt[3]{x}', verbosity: verbose))
          .equals('cube root of x, end cube root');
    });
  });

  group('custom strings that do not opt in keep normal phrasing', () {
    test('brief falls back to the custom strings\' normal wording', () {
      // _PlainStrings does not implement the verbosity interface, so brief
      // speaks the normal phrasing (complex fraction frame), not a
      // half-applied brief variant.
      check(
        _speak(
          r'\frac{x+1}{y+z}',
          verbosity: SpokenMathVerbosity.brief,
          strings: const _PlainStrings(),
        ),
      ).equals('fraction, x plus 1, over y plus z, end fraction');
      // ...while a simple fraction still uses its custom simple wording.
      check(
        _speak(
          r'\frac{a}{b}',
          verbosity: SpokenMathVerbosity.brief,
          strings: const _PlainStrings(),
        ),
      ).equals('a sur b');
    });

    test('strings without their own variants stay at normal wording', () {
      for (final verbosity in SpokenMathVerbosity.values) {
        final spoken = SpokenMath(
          strings: const SpokenMathStrings(),
          verbosity: verbosity,
        ).verbalize(LatexCodec.decode(r'\frac{x+1}{y+z}+\sqrt{x}'));
        check(spoken).equals(
          'fraction, x plus 1, over y plus z, end fraction '
          'plus square root of x, end root',
        );
      }
    });
  });

  group('pronunciation map', () {
    test('overrides symbol names with or without the backslash', () {
      const map = <String, String>{r'\pi': 'pee', 'alpha': 'ALPHA'};
      check(_speak(r'\pi', pronunciations: map)).equals('pee');
      check(_speak(r'\alpha', pronunciations: map)).equals('ALPHA');
      check(_speak('x', pronunciations: const {'x': 'ex'})).equals('ex');
    });

    test('overrides function and big-operator names', () {
      const map = <String, String>{'sin': 'sine', r'\sum': 'summation'};
      check(_speak(r'\sin x', pronunciations: map)).equals('sine x');
      check(_speak(r'\sum_{i=0}^n i', pronunciations: map))
          .contains('summation from');
    });

    test('wins over localized symbol names', () {
      final spoken = SpokenMath(
        strings: LocalizedSpokenMathStrings(const <String, Object?>{
          r'symbol:\pi': 'pi-de',
        }),
        pronunciations: const <String, String>{r'\pi': 'pee'},
      ).verbalize(LatexCodec.decode(r'\pi'));
      check(spoken).equals('pee');
    });

    test('unmapped tokens are unchanged', () {
      check(_speak(r'\pi + x', pronunciations: const {'q': 'cue'}))
          .equals('pi plus x');
    });
  });

  group('SSML export', () {
    test('wraps the spoken text in a speak element', () {
      final ssml = const SpokenMath().verbalizeSsml(LatexCodec.decode('x+1'));
      check(ssml).contains('<speak ');
      check(ssml).contains('xml:lang="en-US"');
      check(ssml).contains('<p>x plus 1</p>');
      check(ssml).endsWith('</speak>');
    });

    test('honours the requested language and escapes XML', () {
      final ssml = const SpokenMath(pronunciations: {'x': 'a & <b>'})
          .verbalizeSsml(LatexCodec.decode('x'), languageCode: 'de-DE');
      check(ssml).contains('xml:lang="de-DE"');
      check(ssml).contains('a &amp; &lt;b&gt;');
    });

    test('an empty language code omits the attribute', () {
      final ssml = const SpokenMath().verbalizeSsml(
        LatexCodec.decode('x'),
        languageCode: '',
      );
      check(ssml.contains('xml:lang')).isFalse;
    });

    test('shares the verbosity and pronunciation pipeline', () {
      final ssml = SpokenMath(
        verbosity: SpokenMathVerbosity.brief,
        pronunciations: const {'x': 'ex'},
      ).verbalizeSsml(LatexCodec.decode(r'\frac{x+1}{y+z}'));
      check(ssml).contains('<p>ex plus 1 over y plus z</p>');
    });
  });

  group('localized bundle verbosity keys', () {
    test('brief.* bundle templates override the English brief wording', () {
      final strings = LocalizedSpokenMathStrings(const <String, Object?>{
        'brief.toThePower': '{base} hoch {power}',
        'verbose.squared': '{base} quadriert, Ende Potenz',
      });
      check(
        SpokenMath(
          strings: strings,
          verbosity: SpokenMathVerbosity.brief,
        ).verbalize(LatexCodec.decode(r'x^{12}')),
      ).equals('x hoch 12');
      check(
        SpokenMath(
          strings: strings,
          verbosity: SpokenMathVerbosity.verbose,
        ).verbalize(LatexCodec.decode('x^2')),
      ).equals('x quadriert, Ende Potenz');
    });
  });

  testWidgets('MathField applies verbosity and pronunciations', (tester) async {
    final handle = tester.ensureSemantics();
    final controller = MathEditingController(initialLatex: r'\frac{\pi}{x+1}');
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MathField(
            controller: controller,
            keyboardType: MathKeyboardType.system,
            spokenMath: const SpokenMathConfig(
              verbosity: SpokenMathVerbosity.brief,
              pronunciations: <String, String>{r'\pi': 'pee'},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final SemanticsData data = tester
        .getSemantics(
          find.byKey(const ValueKey<String>('math-field-semantics')),
        )
        .getSemanticsData();
    check(data.value).contains('pee over x plus 1');
    handle.dispose();
  });
}
