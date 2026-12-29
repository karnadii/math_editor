import 'dart:math';

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'katex_lowering_test.dart' as lowering_test show checkSameDimensions;
import 'latex_codec_test.dart' as codec_test show checkSameRendering;

Map<String, int> _counts(String text) {
  final result = <String, int>{};
  for (final unit in text.codeUnits) {
    if (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d) continue;
    final c = String.fromCharCode(unit);
    result[c] = (result[c] ?? 0) + 1;
  }
  return result;
}

void checkRoundTrip(String source) {
  final document = LatexCodec.decode(source);
  final encoded = LatexCodec.encode(document);
  final again = LatexCodec.encode(LatexCodec.decode(encoded));
  check(again, because: 'idempotent: $source').equals(encoded);
  check(
    _counts(encoded),
    because: 'token multiset: $source',
  ).deepEquals(_counts(source));
  codec_test.checkSameRendering(source, encoded);
  lowering_test.checkSameDimensions(document, source);
}

/// Canonicalisations the encoder is allowed to apply; all other tokens must
/// occur exactly as often in the published LaTeX as in the source:
///  - formatting whitespace is dropped;
///  - group/script braces may be added or removed (`^n` vs `^{n}`, grouping);
///  - `~` is emitted as `\nobreakspace`;
///  - the `\ne` alias is published as `\neq`.
List<String> canonicalTokens(String text) {
  var normalized = text.replaceAll(r'\ ', '\u0001');
  normalized = normalized.replaceAllMapped(
    RegExp(r'\\text\{([^{}]*)\}'),
    (m) => '\\text{${m[1]!.replaceAll(' ', '\u0001')}}',
  );
  normalized = normalized
      .replaceAll(r'\@', r'\')
      // A prime is always a script, including before a letter (`x'y`); the
      // encoder publishes it as `^{\prime}`.
      .replaceAll("'", r'^{\prime}')
      .replaceAll('~', r'\nobreakspace')
      .replaceAllMapped(RegExp(r'\\ne(?![A-Za-z])'), (_) => r'\neq')
      .replaceAllMapped(
        RegExp(
          r'_(\{[^{}]*\}|\\[A-Za-z]+|\\?[A-Za-z0-9])\^(\{[^{}]*\}|\\[A-Za-z]+|\\?[A-Za-z0-9])',
        ),
        (m) => '^${m[2]}_${m[1]}',
      )
      .replaceAll(RegExp(r'\s'), '')
      .replaceAll('{', '')
      .replaceAll('}', '');
  final tokens = <String>[];
  final buffer = StringBuffer();
  void flush() {
    if (buffer.isNotEmpty) {
      tokens.add(buffer.toString());
      buffer.clear();
    }
  }

  for (var i = 0; i < normalized.length; i++) {
    final c = normalized[i];
    if (c == '\u0001') {
      flush();
      tokens.add(' ');
    } else if (c == '\\') {
      flush();
      buffer.write(c);
      i++;
      if (i < normalized.length &&
          (normalized.codeUnitAt(i) >= 0x41 &&
                  normalized.codeUnitAt(i) <= 0x5A ||
              normalized.codeUnitAt(i) >= 0x61 &&
                  normalized.codeUnitAt(i) <= 0x7A)) {
        buffer.write(normalized[i]);
        while (i + 1 < normalized.length &&
            ((normalized.codeUnitAt(i + 1) >= 0x41 &&
                    normalized.codeUnitAt(i + 1) <= 0x5A) ||
                (normalized.codeUnitAt(i + 1) >= 0x61 &&
                    normalized.codeUnitAt(i + 1) <= 0x7A))) {
          i++;
          buffer.write(normalized[i]);
        }
      }
      tokens.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(c);
    }
  }
  flush();
  return tokens;
}

const _atoms = <String>['a', 'b', 'x', '1', r'\alpha'];
const _raws = <String>[
  r'\mathbb{R}',
  r'\hat{x}',
  r'\vec{v}',
  r'\mathrm{a}',
  r'\operatorname{foo}',
  r'\underbrace{a}',
  r'\overset{a}{=}',
  r'\not=',
  r'{a\atop b}',
  r'\mathop{a}',
  r'\color{red}{x}',
  r'\boxed{1}',
];
const _scripts = <String>['^n', '_i', '^n_i', '_i^n', r'^{a^b}', "'"];

String _expression(Random random, int depth) {
  final pick = random.nextInt(depth > 0 ? 11 : 5);
  final atom = _atoms[random.nextInt(_atoms.length)];
  final raw = _raws[random.nextInt(_raws.length)];
  String base() => random.nextBool() ? atom : raw;
  switch (pick) {
    case 0:
      return base();
    case 1:
      return '${base()}${_scripts[random.nextInt(_scripts.length)]}';
    case 2:
      return '\\frac{${base()}}{$atom}';
    case 3:
      return '\\sqrt{${base()}}';
    case 4:
      return '\\sqrt[n]{${base()}}';
    case 5:
      return '\\left(${base()}\\right)';
    case 6:
      return '\\left.${base()}\\right|';
    case 7:
      return '\\sum\\limits_$atom^$atom';
    case 8:
      final env = <String>[
        'pmatrix',
        'bmatrix',
        'cases',
        'aligned',
      ][random.nextInt(4)];
      final gap = random.nextBool() ? r'\\[2pt]' : r'\\';
      final cell = switch (random.nextInt(3)) {
        0 => r'\tag{1}',
        1 => r'\gdef\t{1}',
        _ => base(),
      };
      return '\\begin{$env}$cell&$atom$gap$atom&${base()}\\end{$env}';
    case 9:
      return '\\text{a%b}${base()}';
    default:
      return '${base()}${_scripts[random.nextInt(_scripts.length)]}'
          '${random.nextBool() ? raw : atom}';
  }
}

void main() {
  group('randomised property test (fixed seeds)', () {
    const seeds = <int>[1, 3, 7, 11, 17, 29, 47, 79, 131, 211];
    for (final seed in seeds) {
      test('seed $seed: 220 expressions are stable', () {
        final random = Random(seed);
        var checked = 0;
        var fallbacks = 0;
        for (var i = 0; i < 220; i++) {
          final source = _expression(random, i % 3 == 0 ? 1 : 2);
          final MathDocument document;
          try {
            document = LatexCodec.decode(source);
          } on LatexDecodeException {
            continue; // KaTeX rejects the generated input; not a codec failure.
          }
          checked++;
          if (document.root.children.length == 1 &&
              document.root.children.single is RawLatexNode &&
              (document.root.children.single as RawLatexNode).latex == source) {
            fallbacks++;
          }
          final encoded = LatexCodec.encode(document);
          final redecoded = LatexCodec.decode(encoded);
          final reencoded = LatexCodec.encode(redecoded);
          check(reencoded, because: 'idempotent: $source').equals(encoded);
          check(
            canonicalTokens(encoded),
            because: 'tokens: $source',
          ).deepEquals(canonicalTokens(source));
          codec_test.checkSameRendering(source, encoded);
          lowering_test.checkSameDimensions(document, source);
        }
        check(
          checked,
          because: 'seed $seed checked enough expressions',
        ).isGreaterThan(100);
        // Whole-document degradation must be rare; granular repair keeps
        // siblings structured for the overwhelming majority of inputs.
        check(
          fallbacks / checked,
          because:
              'whole-document fallback rate seed $seed: '
              '$fallbacks/$checked',
        ).isLessThan(0.2);
      });
    }
  });

  group('explicit repros', () {
    const cases = <String>[
      r'\mathop{x}^{a^b}\boxed{1}^2',
      r'\sum{ab}^2',
      r'\sum\sum{ab}^2',
      r'\sum\sum{ab}^2\sum\nolimits',
      r'\sqrt{{ab}^2}',
      r'\sqrt{{ab}^{a^b}}',
      r'\frac{a}{\sqrt{{ab}^{a^b}x}}',
      r'{\underbrace{1}}^{\sqrt{{ab}^{a^b}x}}',
      r'\mathop{\left.x\right|^2\sum\limits}^2',
      r'\color{red}{α}^{a^b}a^2\not=_i',
    ];
    for (final source in cases) {
      test('round-trip: $source', () {
        checkRoundTrip(source);
      });
    }
  });

  group('content must not be dropped', () {
    test(r'\tag{1} inside aligned is kept', () {
      const source = r'\begin{aligned}\tag{1}a\\b\end{aligned}';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: r'\tag{1} content must survive',
      ).contains(r'\tag{1}');
      checkRoundTrip(source);
    });

    test(r'\gdef\t{1} inside aligned is kept', () {
      const source = r'\begin{aligned}\gdef\t{1}a\\b\end{aligned}';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: r'\gdef\t{1} content must survive',
      ).contains(r'\gdef\t{1}');
      checkRoundTrip(source);
    });

    test(r'\\[2pt] row spacing in matrices is kept', () {
      const source = r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}';
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      check(
        encoded,
        because: r'the [2pt] row gap must survive',
      ).contains(r'[2pt]');
      checkRoundTrip(source);
    });
  });

  group('prime canonicalisation', () {
    test(r"f' round-trips stably and renders identically", () {
      const source = r"f'";
      final encoded = LatexCodec.encode(LatexCodec.decode(source));
      final again = LatexCodec.encode(LatexCodec.decode(encoded));
      check(again).equals(encoded);
      codec_test.checkSameRendering(source, encoded);
      lowering_test.checkSameDimensions(LatexCodec.decode(source), source);
    });
  });
}
