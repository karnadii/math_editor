import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

String _encode(String source) => LatexCodec.encode(LatexCodec.decode(source));

void main() {
  group('BigOp plus a script keeps the script separate', () {
    test('editor-built BigOp plus an empty script is idempotent', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          BigOpNode(id: 'sum', operator: r'\sum'),
          ScriptNode(
            id: 'script',
            subscript: MathSlot(<MathNode>[]),
            superscript: MathSlot(<MathNode>[]),
          ),
        ]),
      );
      final once = LatexCodec.encode(document);
      final twice = LatexCodec.encode(LatexCodec.decode(once));
      check(
        twice,
        because: 'the empty script must not merge into the \\sum limits',
      ).equals(once);
      final children = LatexCodec.decode(once).root.children;
      check(
        children.length,
        because: 'BigOp and script stay separate',
      ).equals(2);
      check(children[0]).isA<BigOpNode>();
      check(children[1]).isA<ScriptNode>();
    });

    test(r'\sum{}_{}^{} round-trips with its explicit base', () {
      const source = r'\sum{}^{}_{}';
      final once = _encode(source);
      check(_encode(once), because: 'idempotent').equals(once);
    });
  });

  group('repeated encoding is stable on complex formulas', () {
    const complex = <String>[
      r'\left\langle x\right\rangle+y',
      r'\left\langle a,b\right\rangle\to\left\{c\mid c>0\right\}',
      r'\begin{pmatrix}a&b\\c&d\end{pmatrix}^T',
      r'\sum_{i=1}^{n}\frac{1}{i^2}+\cdots+x_n',
      r'\operatorname{sgn}\xrightarrow{x}\ln 2',
      r'\left\{x\,\middle\|\,x>0\right\}',
      r'\sqrt{\frac{a}{b}}+\sqrt[3]{x}',
      r'\left(\begin{matrix}a\\b\end{matrix}\right)^{-1}',
    ];
    for (final source in complex) {
      test('encode(decode(x)) is idempotent: $source', () {
        final once = _encode(source);
        check(_encode(once), because: 'second encode').equals(once);
      });
    }
  });
}
