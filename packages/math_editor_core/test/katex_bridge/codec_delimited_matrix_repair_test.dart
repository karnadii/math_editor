import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// [0] is a display name, [1] is the source of the unverifiable matrix.
const _environments = <List<String>>[
  <String>['pmatrix', r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}'],
  <String>['bmatrix', r'\begin{bmatrix}a\\[2pt]b\end{bmatrix}'],
  <String>['cases', r'\begin{cases}a\\[2pt]b\end{cases}'],
  <String>[
    r'\left(\begin{matrix}',
    r'\left(\begin{matrix}a\\[2pt]b\end{matrix}\right)',
  ],
];

/// [0] is a display name, [1] is source, [2] is the sibling's decoded type.
const _followers = <List<String>>[
  <String>[r'\sum_i^n', r'\sum_i^n', 'BigOpNode'],
  <String>[r'\frac{c}{d}', r'\frac{c}{d}', 'FractionNode'],
  <String>[r'\mathbb{R}', r'\mathbb{R}', 'RawLatexNode'],
  <String>[r'^T', r'^T', 'ScriptNode'],
  <String>[r'_i', r'_i', 'ScriptNode'],
  <String>[r'macro \alpha', r'\alpha', 'SymbolNode'],
];

void _checkType(MathNode node, String expected) {
  switch (expected) {
    case 'BigOpNode':
      check(node).isA<BigOpNode>();
    case 'FractionNode':
      check(node).isA<FractionNode>();
    case 'RawLatexNode':
      check(node).isA<RawLatexNode>();
    case 'ScriptNode':
      check(node).isA<ScriptNode>();
    case 'SymbolNode':
      check(node).isA<SymbolNode>();
    default:
      fail('unknown expected type: $expected');
  }
}

void main() {
  group('B1b: delimited matrix repair keeps following siblings', () {
    for (final environment in _environments) {
      for (final follower in _followers) {
        final source = r'\sqrt{x}' + environment[1] + follower[1];
        test('${environment[0]} followed by ${follower[0]}', () {
          final document = LatexCodec.decode(source);
          final children = document.root.children;

          check(children.length).equals(3);
          check(children[0]).isA<RadicalNode>();
          check(children[1]).isA<RawLatexNode>();
          check((children[1] as RawLatexNode).latex).equals(environment[1]);
          _checkType(children[2], follower[2]);
          check(LatexCodec.encode(document)).equals(source);
        });
      }
    }
  });
}
