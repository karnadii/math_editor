import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// A KaTeX-ignored `%` comment tail with surrounding whitespace must not
/// collapse the document into a single `RawLatexNode`.
const b1Repros = <String>[
  ' g % a ',
  ' 2 % comment ',
  ' a % x+y ',
  r' \text{x y} % a ',
  r' \ldots % \dots ',
  r' f_{i}^{n} % \dots ',
];

/// An unsupported wrapper with siblings must stay one construct, never
/// split into unbalanced raw fragments such as `\mathrm{b^{2}` + `}`.
const b2Repros = <String>[
  r'x+\mathrm{b^{2}}',
  r'x+\hat{\overline{\partial}}',
  r'x+\vec{\frac{a}{b}}',
  r'2\pm\overline{n}-\mathrm{b^{2}}',
  r"a=2=\mathrm{\infty'''}\le\beta",
  r' {b}\times\mathrm{\sqrt{\cdots}} ',
  r'\text{\text{hello world}}',
  r'\cdots % comment',
  r'\text{\dots}',
];

void _checkStructuredAndCorrect(String source) {
  final document = LatexCodec.decode(source);
  final children = document.root.children;
  check(
    children.length > 1 ||
        (children.isNotEmpty && children.first is! RawLatexNode),
    because: 'must not collapse $source to one raw atom',
  ).isTrue;
  final encoded = LatexCodec.encode(document);
  check(
    LatexCodec.encode(LatexCodec.decode(encoded)),
    because: 'round-trip idempotence for $source',
  ).equals(encoded);
  final lowered = renderNodesToBox(KatexLowering.lower(document));
  final direct = renderToBox(source);
  for (final measurement in <String, double>{
    'width': lowered.width,
    'height': lowered.height,
    'depth': lowered.depth,
  }.entries) {
    final expected = switch (measurement.key) {
      'width' => direct.width,
      'height' => direct.height,
      _ => direct.depth,
    };
    check(
      (measurement.value - expected).abs(),
      because:
          '${measurement.key} of lowered $source vs direct KaTeX '
          '(encoded $encoded)',
    ).isLessThan(1e-6);
  }
}

void main() {
  group('comment tails', () {
    for (final source in b1Repros) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });
  group('unsupported wrappers', () {
    for (final source in b2Repros) {
      test('one construct, KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });
}
