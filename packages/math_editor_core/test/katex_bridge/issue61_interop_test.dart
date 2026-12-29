/// Lowering parity for scripted composite operators and `\verb`.
///
/// These constructs are kept as verbatim atoms, but the atom must own the
/// complete source. Splitting `\mathop{` / `\sum}` or `\verb` / `|…|` into
/// neighbouring raw nodes makes the lowered box differ from a direct KaTeX
/// render even though re-encoding is byte-identical.
library;

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void _checkParity(String source) {
  final document = LatexCodec.decode(source);
  final encoded = LatexCodec.encode(document);
  check(
    LatexCodec.encode(LatexCodec.decode(encoded)),
    because: 'canonical encoding is stable',
  ).equals(encoded);
  final lowered = renderNodesToBox(KatexLowering.lower(document));
  final direct = renderToBox(source);
  check(
    lowered.width,
    because: 'lowered width of $source vs direct KaTeX',
  ).isCloseTo(direct.width, 1e-6);
  check(
    lowered.height,
    because: 'lowered height of $source vs direct KaTeX',
  ).isCloseTo(direct.height, 1e-6);
  check(
    lowered.depth,
    because: 'lowered depth of $source vs direct KaTeX',
  ).isCloseTo(direct.depth, 1e-6);
}

void main() {
  group(r'composite \mathop keeps its complete source', () {
    const sources = <String>[
      r'a\mathop{\sum}_i',
      r'a\mathop{\sum}\limits_i',
      r'\mathop{\sum}_i',
      r'\mathop{\sum}\limits_i',
      r'\mathop{\sum}\limits_{i=0}^{n} a_i',
      r'\mathop{\sum a}^n',
      r'\mathop{\sum a}^n_i',
    ];
    for (final source in sources) {
      test('lowered box matches direct KaTeX: $source', () {
        _checkParity(source);
      });
    }

    test('a scripted composite mathop is one verbatim atom', () {
      final document = LatexCodec.decode(r'a\mathop{\sum}\limits_i');
      check(document.root.children.length).equals(2);
      check(document.root.children.first).isA<SymbolNode>();
      check(document.root.children.last).isA<RawLatexNode>();
      check(
        (document.root.children.last as RawLatexNode).latex,
      ).equals(r'\mathop{\sum}\limits_i');
    });
  });

  group(r'\verb keeps its complete source', () {
    const sources = <String>[
      r'\verb|...|',
      r'\verb|...|+x',
      r'\verb*|...|+x',
      r'\verb|a b|+x',
      r'\verb|{x}|+x',
      r'\verb|50%|+x',
      r'x+\verb|.|',
      r'\verb|\frac{a}{b}|+1',
    ];
    for (final source in sources) {
      test('lowered box matches direct KaTeX: $source', () {
        _checkParity(source);
      });
    }

    test(r'adjacent text keeps \verb as one verbatim atom', () {
      final document = LatexCodec.decode(r'\verb|...|+x');
      check(document.root.children.length).equals(3);
      check(document.root.children.first).isA<RawLatexNode>();
      check(
        (document.root.children.first as RawLatexNode).latex,
      ).equals(r'\verb|...|');
    });
  });
}
