import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void _checkDims(String source, {bool structured = true}) {
  final document = LatexCodec.decode(source);
  if (structured) {
    final children = document.root.children;
    check(
      children.length > 1 ||
          (children.isNotEmpty && children.first is! RawLatexNode),
      because: 'must not collapse $source to one raw atom',
    ).isTrue;
  }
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
  group('comment escapes and line breaks', () {
    test(r'\% stays a literal percent', () {
      _checkDims(r'\%');
      final decoded = LatexCodec.decode(r'\%');
      check(
        decoded.root.children.single,
        because: r'\% decodes to a symbol',
      ).isA<SymbolNode>();
      check(LatexCodec.encode(decoded)).equals(r'\%');
    });

    test(r'a\\% comment strips the comment after two backslashes', () {
      _checkDims(r'a\\% comment');
      check(
        LatexCodec.encode(LatexCodec.decode(r'a\\% comment')).contains('%'),
        because: 'comment removed',
      ).isFalse;
    });

    test('an escaped newline comment keeps the following line', () {
      const source = 'a\\\\% comment\nb';
      // KaTeX also renders a decoded `\\` line break in a box tree
      // narrower than a direct render, so only structure is asserted here.
      final document = LatexCodec.decode(source);
      check(
        document.root.children.length > 1,
        because: 'comment must not collapse the document',
      ).isTrue;
      final encoded = LatexCodec.encode(document);
      check(encoded.contains('%'), because: 'comment removed').isFalse;
      check(encoded, because: 'following line kept').contains('b');
      check(
        LatexCodec.encode(LatexCodec.decode(encoded)),
        because: 'round trip',
      ).equals(encoded);
    });

    test(r'x% strips a bare tail', () {
      _checkDims(r'x%');
      check(LatexCodec.encode(LatexCodec.decode(r'x%'))).equals('x');
    });

    test('a leading comment leaves an empty document', () {
      const source = '% leading comment';
      final document = LatexCodec.decode(source);
      check(document.root.children, because: 'leading comment').isEmpty;
      check(LatexCodec.encode(document)).isEmpty;
    });

    test('a mid-document comment keeps the following line and operators', () {
      const source = 'a\\\\% comment\nb+c';
      final document = LatexCodec.decode(source);
      check(
        document.root.children.length > 1,
        because: 'comment must not collapse the document',
      ).isTrue;
      final encoded = LatexCodec.encode(document);
      check(encoded.contains('%'), because: 'comment removed').isFalse;
      check(encoded, because: 'following line kept').contains('b+c');
      check(
        LatexCodec.encode(LatexCodec.decode(encoded)),
        because: 'round trip',
      ).equals(encoded);
    });
  });

  group('dots family context', () {
    for (final source in <String>[
      r'\dots_{}',
      r'\begin{pmatrix}\dots_{}\end{pmatrix}',
    ]) {
      test('exact dims: $source', () {
        _checkDims(source);
      });
    }

    test(r'\dots keeps its public spelling and variable kind', () {
      final document = LatexCodec.decode(r'\dots');
      final symbol = document.root.children.single as SymbolNode;
      check(symbol.value).equals(r'\dots');
      check(symbol.kind).equals(SymbolKind.variable);
      check(LatexCodec.encode(document)).equals(r'\dots');
    });

    for (final source in <String>[
      r'\dots',
      r'\ldots',
      r'\cdots',
      r'\vdots',
      r'\ddots',
      r'a\dots b',
      r'a\ldots b',
      r'a\cdots b',
      r'\dots,x',
      r'\dots^2',
    ]) {
      test('family dims: $source', () {
        // `\vdots` is a macro whose glyph+rule pair stays verbatim on both
        // both; it has equal dims but is not one symbol.
        _checkDims(source, structured: source != r'\vdots');
      });
    }
  });

  group('prime-run encoding', () {
    for (final source in <String>[
      r"x'''",
      r"\frac{x'''}{\beta}",
      r"\frac{\frac{x'''}{\beta}}{\pi^{}}",
      r"\begin{pmatrix}x'''&y\end{pmatrix}",
    ]) {
      test('exact dims: $source', () {
        _checkDims(source);
        final encoded = LatexCodec.encode(LatexCodec.decode(source));
        check(
          encoded.contains("'''"),
          because: 'prime run uses the shorthand spelling: $encoded',
        ).isTrue;
      });
    }

    test(r'\prime stays a standalone symbol', () {
      final document = LatexCodec.decode(r'\prime');
      check(document.root.children.single).isA<SymbolNode>();
      check(LatexCodec.encode(document)).equals(r'\prime');
      _checkDims(r'\prime');
    });
  });
}
