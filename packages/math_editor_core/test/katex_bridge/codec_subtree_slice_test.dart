import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void _checkNoWholeFallback(MathDocument document, String source) {
  final children = document.root.children;
  final wholeRaw =
      children.length == 1 &&
      children.single is RawLatexNode &&
      (children.single as RawLatexNode).latex == source;
  check(
    wholeRaw,
    because: 'must not collapse to one raw atom: $source',
  ).isFalse;
  check(LatexCodec.encode(document), because: 'verbatim source').equals(source);
}

String _type(MathNode node) => node.runtimeType.toString();

void main() {
  group('non-overlapping subtree slices', () {
    test(r'\sqrt{x} + matrix + \left(y\right)', () {
      const source =
          r'\sqrt{x}\begin{pmatrix}a\\[2pt]b\end{pmatrix}\left(y\right)';
      final children = LatexCodec.decode(source).root.children;

      check(
        children.map(_type).toList(),
      ).deepEquals(<String>['RadicalNode', 'RawLatexNode', 'DelimiterNode']);
      check(
        (children[1] as RawLatexNode).latex,
      ).equals(r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}');
      _checkNoWholeFallback(LatexCodec.decode(source), source);
    });

    test(r'\sqrt{x} + matrix + \left.\frac{c}{d}\right]', () {
      const source =
          r'\sqrt{x}\begin{pmatrix}a\\[2pt]b\end{pmatrix}\left.\frac{c}{d}\right]';
      final children = LatexCodec.decode(source).root.children;

      check(
        children.map(_type).toList(),
      ).deepEquals(<String>['RadicalNode', 'RawLatexNode', 'DelimiterNode']);
      check(
        (children[1] as RawLatexNode).latex,
      ).equals(r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}');
      _checkNoWholeFallback(LatexCodec.decode(source), source);
    });

    test('matrix and sum inside a fraction numerator', () {
      const source = r'\frac{\begin{pmatrix}a\\[2pt]b\end{pmatrix}\sum_i^n}{c}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(1);
      final fraction = children.single;
      check(fraction).isA<FractionNode>();
      final numerator = (fraction as FractionNode).numerator.children;
      check(
        numerator.map(_type).toList(),
      ).deepEquals(<String>['RawLatexNode', 'BigOpNode']);
      check(
        (numerator.first as RawLatexNode).latex,
      ).equals(r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}');
      _checkNoWholeFallback(document, source);
    });

    test('matrix and sum inside a nested radical', () {
      const source =
          r'\sqrt{\sqrt{x}\begin{pmatrix}a\\[2pt]b\end{pmatrix}\sum_i^n}';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(1);
      final outer = children.single;
      check(outer).isA<RadicalNode>();
      final radicand = (outer as RadicalNode).radicand.children;
      check(
        radicand.map(_type).toList(),
      ).deepEquals(<String>['RadicalNode', 'RawLatexNode', 'BigOpNode']);
      check(
        (radicand[1] as RawLatexNode).latex,
      ).equals(r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}');
      _checkNoWholeFallback(document, source);
    });

    test(r'matrix ^T then \sum_i^n keeps three siblings', () {
      const source = r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}^T\sum_i^n';
      final document = LatexCodec.decode(source);
      final children = document.root.children;

      check(children.length).equals(3);
      check(
        children.map(_type).toList(),
      ).deepEquals(<String>['RawLatexNode', 'ScriptNode', 'BigOpNode']);
      check(
        (children.first as RawLatexNode).latex,
      ).equals(r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}');
      _checkNoWholeFallback(document, source);
    });
  });
}
