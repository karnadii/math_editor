import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  group('repair degrades only the unprovable subtree', () {
    test('aligned tag: FractionNode sibling stays structured', () {
      const source = r'\frac{a}{b}\begin{aligned}\tag{1}a\\b\end{aligned}';
      const aligned = r'\begin{aligned}\tag{1}a\\b\end{aligned}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(2);
      check(children[0]).isA<FractionNode>();
      check(children[1]).isA<RawLatexNode>();
      check((children[1] as RawLatexNode).latex).equals(aligned);
      check(LatexCodec.encode(document)).equals(source);
    });

    test('matrix [2pt]: BigOpNode sibling stays structured', () {
      const source = r'\sum_i^n\begin{pmatrix}a\\[2pt]b\end{pmatrix}';
      const matrix = r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(2);
      check(children[0]).isA<BigOpNode>();
      check(children[1]).isA<RawLatexNode>();
      check((children[1] as RawLatexNode).latex).equals(matrix);
      check(LatexCodec.encode(document)).equals(source);
    });

    test('a structured sibling that precedes the bad construct is kept', () {
      const source = r'\begin{aligned}\tag{1}a\\b\end{aligned}\frac{a}{b}';
      const aligned = r'\begin{aligned}\tag{1}a\\b\end{aligned}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(2);
      check(children[0]).isA<RawLatexNode>();
      check((children[0] as RawLatexNode).latex).equals(aligned);
      check(children[1]).isA<FractionNode>();
      check(LatexCodec.encode(document)).equals(source);
    });

    test('both outer siblings stay structured when the middle one fails', () {
      const source =
          r'\frac{a}{b}\begin{aligned}\tag{1}c\\d\end{aligned}\sqrt{x}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(3);
      check(children[0]).isA<FractionNode>();
      check(children[1]).isA<RawLatexNode>();
      check(children[2]).isA<RadicalNode>();
      check(LatexCodec.encode(document)).equals(source);
    });
  });
}
