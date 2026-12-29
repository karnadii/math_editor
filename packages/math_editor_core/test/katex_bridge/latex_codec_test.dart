import 'dart:io';

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Returns the ordered `(text, font, size)` signature of every glyph in the
/// box tree, walking children in render order.
List<String> glyphSignature(BoxNode box) {
  final result = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text, :final font, :final size):
        result.add('$text|${font.fontName}|$size');
      case HBoxNode(:final children):
        for (final child in children) {
          visit(child);
        }
      case SpanNode(:final children):
        for (final child in children) {
          visit(child);
        }
      case VListNode(:final positions):
        for (final position in positions) {
          visit(position.box);
        }
      case EncloseNode(:final child):
        visit(child);
      case KernNode():
      case RuleNode():
      case SvgPathNode():
      case ImageNode():
      case TextRunNode():
        break;
      case _:
        break;
    }
  }

  visit(box);
  return result;
}

void checkSameRendering(String source, String encoded) {
  const options = KatexOptions(preserveInlineTags: true);
  final expected = renderToBox(source, options: options);
  final actual = renderToBox(encoded, options: options);
  check(actual.width).isCloseTo(expected.width, 1e-6);
  check(actual.height).isCloseTo(expected.height, 1e-6);
  check(actual.depth).isCloseTo(expected.depth, 1e-6);
  check(glyphSignature(actual)).deepEquals(glyphSignature(expected));
}

List<String> loadCorpus() {
  final file = File('test/fixtures/latex_corpus.txt');
  check(file.existsSync(), because: 'latex corpus fixture exists').isTrue;
  return file
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

void main() {
  final corpus = loadCorpus();
  final ids = SequentialIdGenerator();

  group('LatexCodec mapping', () {
    test('symbols map to symbol kinds', () {
      final x = LatexCodec.decode(r'x', ids: ids).root.children.single;
      check(x).isA<SymbolNode>();
      check((x as SymbolNode).kind).equals(SymbolKind.variable);
      check(x.value).equals('x');

      final two =
          LatexCodec.decode(r'2', ids: ids).root.children.single as SymbolNode;
      check(two.kind).equals(SymbolKind.number);

      final plus =
          LatexCodec.decode(r'+', ids: ids).root.children.single as SymbolNode;
      check(plus.kind).equals(SymbolKind.operator);

      final equals =
          LatexCodec.decode(r'=', ids: ids).root.children.single as SymbolNode;
      check(equals.kind).equals(SymbolKind.relation);

      final alpha =
          LatexCodec.decode(r'\alpha', ids: ids).root.children.single
              as SymbolNode;
      check(alpha.kind).equals(SymbolKind.variable);
      check(alpha.value).equals(r'\alpha');
    });

    test('neq maps to a relation symbol', () {
      final node =
          LatexCodec.decode(r'\neq', ids: ids).root.children.single
              as SymbolNode;
      check(node.kind).equals(SymbolKind.relation);
      check(node.value).equals(r'\neq');
      check(
        LatexCodec.encode(LatexCodec.decode(r'\neq', ids: ids)),
      ).equals(r'\neq');
    });

    test('uppercase var Greek forms map to structured symbols', () {
      for (final name in <String>[
        'varGamma',
        'varDelta',
        'varTheta',
        'varLambda',
        'varXi',
        'varPi',
        'varSigma',
        'varUpsilon',
        'varPhi',
        'varPsi',
        'varOmega',
      ]) {
        final node = LatexCodec.decode(
          '\\$name',
          ids: ids,
        ).root.children.single;
        check(node is SymbolNode, because: name).isTrue;
        final symbol = node as SymbolNode;
        check(symbol.value, because: name).equals('\\$name');
        check(symbol.kind, because: name).equals(SymbolKind.variable);
        final encoded = LatexCodec.encode(
          LatexCodec.decode('\\$name', ids: ids),
        );
        check(encoded, because: name).equals('\\$name');
      }
    });

    test('fraction and radical map to structured nodes', () {
      final fraction = LatexCodec.decode(
        r'\frac{a}{b}',
        ids: ids,
      ).root.children.single;
      check(fraction).isA<FractionNode>();

      final radical =
          LatexCodec.decode(r'\sqrt[3]{x}', ids: ids).root.children.single
              as RadicalNode;
      check(radical.index).isNotNull();
      check(
        LatexCodec.encode(LatexCodec.decode(r'\sqrt{x}', ids: ids)),
      ).equals(r'\sqrt{x}');
    });

    test('scripts are siblings except on big operators', () {
      final children = LatexCodec.decode(r'x_i^2', ids: ids).root.children;
      check(children.length).equals(2);
      check(children.first).isA<SymbolNode>();
      check(children.last).isA<ScriptNode>();
      check((children.last as ScriptNode).superscript).isNotNull();
      check((children.last as ScriptNode).subscript).isNotNull();

      final sum = LatexCodec.decode(
        r'\sum_{i=1}^n',
        ids: ids,
      ).root.children.single;
      check(sum).isA<BigOpNode>();
      final big = sum as BigOpNode;
      check(big.lower).isNotNull();
      check(big.upper).isNotNull();
    });

    test('big operators and function names map distinctly', () {
      check(
        LatexCodec.decode(r'\sum', ids: ids).root.children.single,
      ).isA<BigOpNode>();
      check(
        LatexCodec.decode(r'\int', ids: ids).root.children.single,
      ).isA<BigOpNode>();
      check(
        LatexCodec.decode(r'\lim', ids: ids).root.children.single,
      ).isA<BigOpNode>();
      final sin = LatexCodec.decode(r'\sin x', ids: ids).root.children.first;
      check(sin).isA<FunctionNode>();
      check((sin as FunctionNode).name).equals('sin');
    });

    test('delimiters, text and raw fallbacks decode', () {
      check(
        LatexCodec.decode(r'\left(x\right)', ids: ids).root.children.single,
      ).isA<DelimiterNode>();
      check(
        LatexCodec.decode(r'\text{hi}', ids: ids).root.children.single,
      ).isA<TextNode>();
      final raw = LatexCodec.decode(r'{ab}^2', ids: ids).root.children.single;
      check(raw).isA<RawLatexNode>();
      check((raw as RawLatexNode).latex).equals(r'{ab}^2');
    });

    test('plain parens are symbol nodes, not delimiters', () {
      final children = LatexCodec.decode(r'(x)', ids: ids).root.children;
      check(children.length).equals(3);
      check((children.first as SymbolNode).kind).equals(SymbolKind.open);
      check((children.last as SymbolNode).kind).equals(SymbolKind.close);
    });

    test('extension API mirrors LatexCodec', () {
      final document = mathDocumentFromLatex(r'\frac{a}{b}', ids: ids);
      check(document.toLatex()).equals(r'\frac{a}{b}');
    });
  });

  group('matrix mapping', () {
    for (final environment in <String>[
      'pmatrix',
      'bmatrix',
      'cases',
      'aligned',
      'matrix',
    ]) {
      test(r'\begin{…} decodes to a structured MatrixNode: $environment', () {
        final latex = '\\begin{$environment}a&b\\\\c&d\\end{$environment}';
        final document = LatexCodec.decode(latex, ids: ids);
        final node = document.root.children.single;
        check(node).isA<MatrixNode>();
        final matrix = node as MatrixNode;
        check(matrix.environment).equals(environment);
        check(matrix.rows.length).equals(2);
        check(matrix.rows.first.length).equals(2);
        check(matrix.rows.last.length).equals(2);
        check(document.toLatex()).equals(latex);
      });
    }

    test('ragged rows survive a decode/encode round-trip', () {
      final document = mathDocumentFromLatex(
        r'\begin{matrix}a&b\\c\end{matrix}',
      );
      final node = document.root.children.single as MatrixNode;
      check(node.rows.last.length).equals(1);
      check(document.toLatex()).equals(r'\begin{matrix}a&b\\c\end{matrix}');
    });

    test(r'\begin{array} stays a raw fallback', () {
      final document = mathDocumentFromLatex(
        r'\begin{array}{cc}a&b\end{array}',
      );
      check(document.root.children.single).isA<RawLatexNode>();
    });
  });

  group('invalid input', () {
    for (final input in <String>[r'\frac{a}', r'\left(', 'x^', r'\frac{1}{2']) {
      test('throws LatexDecodeException with an offset: $input', () {
        try {
          LatexCodec.decode(input, ids: ids);
          fail('Expected LatexDecodeException for $input');
        } on LatexDecodeException catch (error) {
          check(error.offset).isNotNull();
          check(error.message).isNotEmpty;
        }
      });
    }
  });

  group('corpus lossless properties', () {
    test('fixture has at least 150 expressions', () {
      check(corpus.length >= 150).isTrue;
    });

    for (final source in corpus) {
      test('round-trips: $source', () {
        final document = LatexCodec.decode(source, ids: ids);
        final encoded = LatexCodec.encode(document);

        // Property 1: decode(encode(d)) equals d, ignoring ids.
        final redecoded = LatexCodec.decode(encoded, ids: ids);
        check(redecoded.equalsIgnoringIds(document)).isTrue;
        check(encoded).equals(document.toLatex());

        // Property 2: identical rendering and glyph sequence.
        checkSameRendering(source, encoded);
      });
    }
  });
}
