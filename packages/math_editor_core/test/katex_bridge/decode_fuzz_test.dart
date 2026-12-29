/// A large deterministic corpus proving that
/// `decode` only ever throws `LatexDecodeException`. The corpus covers the
/// prime, ellipsis and nested-script families plus garbage and sentinel-like
/// input; every generated string is passed through the public `decode`.
library;

import 'dart:math';

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const _atoms = <String>[
  // Primes and scripts.
  "'",
  "''",
  "'''",
  '^2',
  '_i',
  '^{x_y}',
  '_{x^y}',
  '_{x_a^b}^c',
  '^{\\frac{}{}}',
  'x',
  'f',
  '+',
  '=',
  '(',
  ')',
  // Ellipsis family.
  r'\cdots',
  r'\ddots',
  r'\ldots',
  r'\mathellipsis',
  '…',
  '⋯',
  '⋱',
  r'\vdots',
  r'\dotsb',
  // Fragments that previously took the repair path.
  r'\left(',
  r'\right)',
  r'\left\langle',
  r'\right\rangle',
  r'\middle|',
  r'\frac{}{}',
  r'\sqrt{}',
  r'\operatorname{sgn}',
  r'\xrightarrow{x}',
  r'\ln',
  r'\sum',
  r'\begin{pmatrix}\end{pmatrix}',
  r'\begin{cases}a\end{cases}',
  r'\ ',
  ',',
  // Sentinel-like and malformed input.
  r'\phantom{ZZMEB:Rzzzz}',
  r'\phantom{ZZMEB:B-001}',
  r'\phantom{ZZMEB:S0030003a}',
  r'\@cdots',
  '%',
  '&',
  '#',
  '{',
  '}',
];

List<String> _generatedCorpus() {
  final random = Random(1301);
  final corpus = <String>[];
  for (var i = 0; i < 5000; i++) {
    final length = 1 + random.nextInt(7);
    final buffer = StringBuffer();
    for (var j = 0; j < length; j++) {
      if (random.nextInt(5) == 0) {
        buffer.write(String.fromCharCode(0x20 + random.nextInt(95)));
      } else {
        buffer.write(_atoms[random.nextInt(_atoms.length)]);
      }
    }
    corpus.add(buffer.toString());
  }
  return corpus;
}

List<String> _targetedCorpus() {
  final corpus = <String>[];
  const bases = <String>['x', 'f', r'\alpha', r'\sum', r'\sin x', '{ab}'];
  const primes = <String>["'", "''", "'''", "''''"];
  const tails = <String>['', ' x', '+y', r'\cdots z', '_i', '^2'];
  for (final base in bases) {
    for (final prime in primes) {
      for (final tail in tails) {
        corpus.add('$base$prime$tail');
      }
    }
  }
  for (final dots in <String>[
    r'\cdots',
    r'\ddots',
    r'\ldots',
    r'\mathellipsis',
    '…',
    '⋯',
    '⋱',
  ]) {
    for (final frame in <String>[r'a$b', r'$b a', r'x_1+$+x_n', r'$_i^2']) {
      corpus.add(frame.replaceAll(r'$', dots));
    }
  }
  const nested = <String>[
    r'x_{x_a^b}^c',
    r'x_{x^a_b}_c',
    r'x_{\sin x}^{\frac{}{}}',
    r'x_{a_{b_c^d}^e}^f',
    r'\sqrt{x_{a^b}^c}',
    r'\frac{x_{a^b}^c}{y_{d^e}^f}',
    r'\sum_{i_{a^b}^c}^{n_{d^e}^f}x',
  ];
  for (final script in nested) {
    for (final prefix in <String>['', 'a+', r'\left(', r'\sqrt{']) {
      final suffix = prefix == r'\left(' ? r'\right)' : '';
      corpus.add('$prefix$script$suffix');
    }
  }
  return corpus;
}

void main() {
  final corpus = <String>[..._generatedCorpus(), ..._targetedCorpus()];
  test(
    'decode throws only LatexDecodeException on ${corpus.length} inputs',
    () {
      check(corpus.length, because: 'corpus size').isGreaterThan(4999);
      var unexpected = 0;
      for (final source in corpus) {
        try {
          LatexCodec.decode(source);
        } on LatexDecodeException {
          // Invalid LaTeX is the one documented failure mode.
        } catch (error) {
          unexpected++;
          if (unexpected == 1) {
            // fail with the first repro so the failure line is actionable.
            fail('decode($source) leaked ${error.runtimeType}: $error');
          }
        }
      }
      check(unexpected, because: 'unexpected decode errors').equals(0);
    },
  );

  test('garbage fuzz never leaks a RangeError (3000 strings)', () {
    final random = Random(99);
    const alphabet = 'abx01+-^_\\\'\\[]{}%&,;';
    for (var i = 0; i < 3000; i++) {
      final length = 1 + random.nextInt(24);
      final buffer = StringBuffer();
      for (var j = 0; j < length; j++) {
        buffer.write(alphabet[random.nextInt(alphabet.length)]);
      }
      final source = buffer.toString();
      try {
        LatexCodec.decode(source);
      } on LatexDecodeException {
        // expected for malformed LaTeX
      } catch (error) {
        fail('decode($source) leaked ${error.runtimeType}: $error');
      }
    }
  });
}
