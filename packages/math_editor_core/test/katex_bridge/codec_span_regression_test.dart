import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'katex_lowering_test.dart' as lowering_test show checkSameDimensions;
import 'latex_codec_test.dart' as codec_test show checkSameRendering;

Map<String, int> _contentCounts(String text) {
  final counts = <String, int>{};
  for (final codeUnit in text.codeUnits) {
    if (codeUnit == 0x20 || codeUnit == 0x09 || codeUnit == 0x0a) continue;
    final char = String.fromCharCode(codeUnit);
    counts[char] = (counts[char] ?? 0) + 1;
  }
  return counts;
}

void _checkRoundTrip(String source) {
  final document = LatexCodec.decode(source);
  final encoded = LatexCodec.encode(document);
  final reencoded = LatexCodec.encode(LatexCodec.decode(encoded));
  check(
    reencoded,
    because: 'encode(decode(encode(decode(s)))) is idempotent',
  ).equals(encoded);
  check(
    _contentCounts(encoded),
    because: 'encoded content keeps every token',
  ).deepEquals(_contentCounts(source));
  codec_test.checkSameRendering(source, encoded);
  lowering_test.checkSameDimensions(document, source);
}

const _bases = <String>[
  r'\mathbb{R}',
  r'\hat{x}',
  r'\vec{v}',
  r'\mathrm{a}',
  r'\operatorname{foo}',
  r'\underbrace{a}',
  r'\not=',
  r'{a\atop b}',
  r'\mathop{a}',
  r'\mathop{a}\limits',
];

void main() {
  group('raw followed by raw', () {
    for (final source in <String>[
      r'\mathbb{R}\hat{x}\vec{v}',
      r'\hat{x}\hat{y}',
      r'\mathbb{R}\mathbb{N}',
      r'\mathrm{ab}\mathrm{cd}_1',
    ]) {
      test('repro: $source', () {
        _checkRoundTrip(source);
      });
    }
  });

  group('raw inside scripts and sqrt', () {
    for (final source in <String>[
      r'x^{\hat{y}^2}',
      r'\sqrt{\hat{x}^2}',
      r'\mathbb{R}^{\mathbb{N}^2}',
      r'\mathbb{R}^{\mathbb{N}}',
      r'\frac{\mathbb{R}^n}{\hat{x}_i}',
    ]) {
      test('repro: $source', () {
        _checkRoundTrip(source);
      });
    }
  });

  group('explicit limits render with the right size', () {
    for (final source in <String>[r'\sum\limits_i^n a', r'\int\limits_0^1 f']) {
      test('lowered box matches source: $source', () {
        final document = LatexCodec.decode(source);
        lowering_test.checkSameDimensions(document, source);
      });
    }
  });

  group('raw cells in environments', () {
    for (final env in <String>['pmatrix', 'bmatrix', 'cases', 'aligned']) {
      test('repro: $env', () {
        _checkRoundTrip('\\begin{$env}\\mathbb{R}&a\\\\a&b\\end{$env}');
      });
    }
  });

  group('corpus: raw-then-raw', () {
    for (final first in _bases) {
      for (final second in _bases) {
        final source = '$first$second';
        test('pair: $source', () {
          _checkRoundTrip(source);
        });
      }
    }
  });

  group('corpus: raw inside containers', () {
    final containers = <String Function(String)>[
      (raw) => 'x^{$raw}',
      (raw) => 'x_{$raw}',
      (raw) =>
          r'\frac{'
          '$raw'
          r'}{a}',
      (raw) =>
          r'\frac{a}{'
          '$raw'
          r'}',
      (raw) =>
          r'\sqrt{'
          '$raw'
          r'}',
      (raw) =>
          r'\sqrt[n]{'
          '$raw'
          r'}',
      (raw) =>
          r'\left('
          '$raw'
          r'\right)',
      (raw) =>
          r'\text{a}'
          '$raw',
      (raw) =>
          '$raw'
          r'\text{a}',
    ];
    for (final base in _bases) {
      for (final container in containers) {
        final source = container(base);
        test('container: $source', () {
          _checkRoundTrip(source);
        });
      }
    }
  });

  group('corpus: raw in matrix cells (first/middle/last, two rows)', () {
    for (final env in <String>['pmatrix', 'bmatrix', 'cases', 'aligned']) {
      for (final base in _bases) {
        for (final position in <int>[0, 1, 3]) {
          final cells = <String>['a', 'b', 'c', 'd'];
          cells[position] = base;
          final source =
              '\\begin{$env}'
              '${cells[0]}&${cells[1]}'
              r'\\'
              '${cells[2]}&${cells[3]}'
              '\\end{$env}';
          test('cell $position in $env: $source', () {
            _checkRoundTrip(source);
          });
        }
      }
    }
  });
}
