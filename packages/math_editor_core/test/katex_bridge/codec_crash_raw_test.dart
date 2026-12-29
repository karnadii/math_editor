import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'latex_codec_test.dart' show checkSameRendering;

/// A whole-document raw atom is a collapse: nothing in the formula is editable.
bool _isWholeDocumentRaw(MathDocument document) {
  final children = document.root.children;
  return children.length == 1 && children.single is RawLatexNode;
}

void _checkStructuredRoundTrip(String source) {
  final document = LatexCodec.decode(source);
  check(
    _isWholeDocumentRaw(document),
    because: 'must not collapse $source to one raw atom',
  ).isFalse;
  final encoded = LatexCodec.encode(document);
  final redecoded = LatexCodec.decode(encoded);
  check(
    LatexCodec.encode(redecoded),
    because: 'encode(decode(encode(decode($source)))) is idempotent',
  ).equals(encoded);
  checkSameRendering(source, encoded);
}

void main() {
  group('decode crashes on valid LaTeX', () {
    const repros = <String>[
      "y''+y=0",
      "y''+y'+y=0",
      "f''(x)+f'(x)",
      "x''+x'",
      r'a_1,a_2,\cdots,a_n',
      r'a\cdots b\vdots c',
      r'\ldots,\cdots,\vdots',
      r'x_{x_a^b}^c',
      r'x_{\sin x}^{\frac{}{}}',
      r'\operatorname{sgn}\xrightarrow{x}\ln 2',
    ];
    for (final source in repros) {
      test('decodes structured and round-trips: $source', () {
        _checkStructuredRoundTrip(source);
      });
    }

    test(r'\left\{x\,\middle\|\,x>0\right\} does not throw', () {
      // `\middle` is the one construct the fork renders verbatim, so a raw
      // fallback is allowed here; a crash is not.
      const source = r'\left\{x\,\middle\|\,x>0\right\}';
      final document = LatexCodec.decode(source);
      final encoded = LatexCodec.encode(document);
      check(
        LatexCodec.encode(LatexCodec.decode(encoded)),
        because: 'set-builder round-trips',
      ).equals(encoded);
    });
  });

  group('common formulas collapse to one raw atom', () {
    const repros = <String>[
      "f''(x)",
      "f'''(x)",
      "u'v+uv'",
      "a'b'c'",
      "f'(x)+f''(x)",
      "f(x)=x^2,\\ f'(x)=2x,\\ f''(x)=2",
      r'x_{a^b}^c',
      r'\int_{a_1}^{b_2}f',
    ];
    for (final source in repros) {
      test('stays structured: $source', () {
        _checkStructuredRoundTrip(source);
      });
    }

    test('a prime is an editable script, not a raw atom', () {
      final children = LatexCodec.decode("f''(x)").root.children;
      check(children.length, because: 'f, script and (x)').equals(5);
      check(children[1]).isA<ScriptNode>();
      final script = children[1] as ScriptNode;
      check(script.superscript!.children.length).equals(2);
      for (final child in script.superscript!.children) {
        check(child).isA<SymbolNode>();
        check((child as SymbolNode).value).equals(r'\prime');
      }
    });
  });

  group('empty environments decode', () {
    for (final environment in <String>[
      'pmatrix',
      'cases',
      'bmatrix',
      'matrix',
    ]) {
      final source = '\\begin{$environment}\\end{$environment}';
      test('empty $environment round-trips as a structured grid', () {
        final document = LatexCodec.decode(source);
        check(document.root.children.single).isA<MatrixNode>();
        final encoded = LatexCodec.encode(document);
        check(
          encoded,
          because: 'empty environment stays verbatim',
        ).equals(source);
        check(
          LatexCodec.encode(LatexCodec.decode(encoded)),
          because: 'idempotent',
        ).equals(encoded);
        checkSameRendering(source, encoded);
      });
    }
  });

  group('decode never leaks an unexpected error', () {
    for (final source in <String>[
      r'\phantom{ZZMEB:Rzzzz}',
      r'\phantom{ZZMEB:B-001}',
      "y''+y=0",
      r'\begin{pmatrix}\end{pmatrix}',
    ]) {
      test('only LatexDecodeException can escape: $source', () {
        try {
          LatexCodec.decode(source);
        } on LatexDecodeException {
          // Expected for genuinely invalid input.
        } catch (error) {
          fail('decode leaked ${error.runtimeType}: $error');
        }
      });
    }
  });
}
