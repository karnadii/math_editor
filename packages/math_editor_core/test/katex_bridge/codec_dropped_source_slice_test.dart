import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

String _type(MathNode node) => node.runtimeType.toString();

void _check(
  String source,
  List<String> types, {
  Map<int, String> rawLatex = const <int, String>{},
}) {
  final document = LatexCodec.decode(source);
  final children = document.root.children;

  check(
    children.map(_type).toList(),
    because: 'node types: $source',
  ).deepEquals(types);
  for (final entry in rawLatex.entries) {
    final node = children[entry.key];
    check(node).isA<RawLatexNode>();
    check(
      (node as RawLatexNode).latex,
      because: 'verbatim slice: $source',
    ).equals(entry.value);
  }
  check(
    LatexCodec.encode(document),
    because: 'encode(decode(source)) preserves every token: $source',
  ).equals(source);
  check(
    children.length == 1 && children.single is RawLatexNode,
    because: 'must not collapse to one raw atom: $source',
  ).isFalse;
}

void main() {
  group('brace-balanced slices with dropped \\tag', () {
    const taggedRoot = r'\sqrt{\tag{1}}';
    const taggedRadicand = r'\sqrt{\tag{1}x}';
    const taggedDenominator = r'\frac{a}{\tag{1}}';

    test(r'\sqrt{\tag{1}}\sum_i^n', () {
      _check(
        r'\sqrt{\tag{1}}\sum_i^n',
        <String>['RawLatexNode', 'BigOpNode'],
        rawLatex: <int, String>{0: taggedRoot},
      );
    });
    test(r'\sqrt{\tag{1}}\sqrt{x}', () {
      _check(
        r'\sqrt{\tag{1}}\sqrt{x}',
        <String>['RawLatexNode', 'RadicalNode'],
        rawLatex: <int, String>{0: taggedRoot},
      );
    });
    test(r'\sqrt{\tag{1}}\frac{a}{b}', () {
      _check(
        r'\sqrt{\tag{1}}\frac{a}{b}',
        <String>['RawLatexNode', 'FractionNode'],
        rawLatex: <int, String>{0: taggedRoot},
      );
    });
    test(r'\sqrt{\tag{1}}\left(y\right)', () {
      _check(
        r'\sqrt{\tag{1}}\left(y\right)',
        <String>['RawLatexNode', 'DelimiterNode'],
        rawLatex: <int, String>{0: taggedRoot},
      );
    });
    test(r'\sqrt{\tag{1}}\begin{pmatrix}a\\[2pt]b\end{pmatrix}', () {
      _check(
        r'\sqrt{\tag{1}}\begin{pmatrix}a\\[2pt]b\end{pmatrix}',
        <String>['RawLatexNode', 'RawLatexNode'],
        rawLatex: <int, String>{
          0: taggedRoot,
          1: r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}',
        },
      );
    });
    test(r'\sqrt{\tag{1}}\mathbb{R}^n', () {
      _check(
        r'\sqrt{\tag{1}}\mathbb{R}^n',
        <String>['RawLatexNode', 'RawLatexNode', 'ScriptNode'],
        rawLatex: <int, String>{0: taggedRoot, 1: r'\mathbb{R}'},
      );
    });
    test(r'\sqrt{\tag{1}}x', () {
      _check(
        r'\sqrt{\tag{1}}x',
        <String>['RawLatexNode', 'SymbolNode'],
        rawLatex: <int, String>{0: taggedRoot},
      );
    });
    test(r'\sqrt{\tag{1}x}\sqrt{x}', () {
      _check(
        r'\sqrt{\tag{1}x}\sqrt{x}',
        <String>['RawLatexNode', 'RadicalNode'],
        rawLatex: <int, String>{0: taggedRadicand},
      );
    });

    // \frac{a}{\tag{1}} followed by eight different structured siblings.
    const followers = <List<String>>[
      <String>[r'\sum_i^n', 'BigOpNode'],
      <String>[r'\sqrt{x}', 'RadicalNode'],
      <String>[r'\frac{c}{d}', 'FractionNode'],
      <String>[r'\left(y\right)', 'DelimiterNode'],
      <String>[r'\begin{pmatrix}a\\[2pt]b\end{pmatrix}', 'RawLatexNode'],
      <String>[r'\alpha', 'SymbolNode'],
      <String>[r'^T', 'ScriptNode'],
      <String>[r'_i', 'ScriptNode'],
    ];
    for (final follower in followers) {
      test('$taggedDenominator${follower[0]}', () {
        final source = '$taggedDenominator${follower[0]}';
        final raw = <int, String>{0: taggedDenominator};
        if (follower[1] == 'RawLatexNode') raw[1] = follower[0];
        _check(source, <String>['RawLatexNode', follower[1]], rawLatex: raw);
      });
    }

    test(r'\sqrt{x}\sqrt{\tag{1}}\sum_i^n', () {
      _check(
        r'\sqrt{x}\sqrt{\tag{1}}\sum_i^n',
        <String>['RadicalNode', 'RawLatexNode', 'BigOpNode'],
        rawLatex: <int, String>{1: taggedRoot},
      );
    });
    test(r'\sqrt{x}\frac{a}{\tag{1}}\sum_i^n', () {
      _check(
        r'\sqrt{x}\frac{a}{\tag{1}}\sum_i^n',
        <String>['RadicalNode', 'RawLatexNode', 'BigOpNode'],
        rawLatex: <int, String>{1: taggedDenominator},
      );
    });
  });

  group('dropped \\tag before a delimiter keeps its slice', () {
    test(r'a\tag{1}\left(y\right)', () {
      _check(
        r'a\tag{1}\left(y\right)',
        <String>['SymbolNode', 'RawLatexNode'],
        rawLatex: <int, String>{1: r'\tag{1}\left(y\right)'},
      );
    });
  });

  group('dropped macro definition keeps its slice', () {
    test(r'\sqrt{\gdef\t{1}}x', () {
      _check(
        r'\sqrt{\gdef\t{1}}x',
        <String>['RawLatexNode', 'SymbolNode'],
        rawLatex: <int, String>{0: r'\sqrt{\gdef\t{1}}'},
      );
    });
  });
}
