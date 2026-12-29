import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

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
  group('a comment after an operator', () {
    for (final source in <String>['a+%', r'\ldots+%', r'\dots+%']) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });

  group('related % tails', () {
    for (final source in <String>[
      'a%',
      r'\ldots%',
      r'\dots%',
      'x+%',
      'a+%b',
      r'\ldots+%b',
      r'\dots+%b',
      r'\frac{a}{b}+%',
      'a+%+',
      r'a+\ldots+%',
    ]) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });
}
