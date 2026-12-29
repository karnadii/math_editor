import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

import 'katex_lowering_test.dart' show checkSameDimensions;

MathDocument _document(String name) => MathDocument(
  root: MathSlot(<MathNode>[FunctionNode(id: 'f', name: name)]),
);

void main() {
  group('operatorname encode/decode', () {
    test('host-defined names encode as operatorname and round-trip', () {
      for (final name in <String>['sgn', 'nCr', 'tr', 'lim sup']) {
        final latex = _document(name).toLatex();
        check(latex, because: name).equals('\\operatorname{$name}');
        final decoded = mathDocumentFromLatex(latex);
        final node = decoded.root.children.single;
        check(node, because: name).isA<FunctionNode>();
        check((node as FunctionNode).name).equals(name);
        check(decoded.toLatex()).equals(latex);
      }
    });

    test('every accepted name decodes back unchanged', () {
      for (final name in <String>[
        'mod',
        'a-b',
        "sin'",
        'é',
        'lim sup',
        '∑',
        '©',
        'a b',
      ]) {
        final latex = _document(name).toLatex();
        final node = mathDocumentFromLatex(latex).root.children.single;
        check(node, because: name).isA<FunctionNode>();
        check((node as FunctionNode).name, because: name).equals(name);
      }
    });

    test('every safe ASCII name round-trips and lowers exactly', () {
      const forbidden = <String>{
        '{',
        '}',
        r'\',
        '#',
        r'$',
        '%',
        '&',
        '^',
        '_',
        '~',
        ' ',
      };
      for (var code = 0x21; code <= 0x7e; code++) {
        final name = String.fromCharCode(code);
        if (forbidden.contains(name)) continue;
        final document = _document(name);
        final latex = document.toLatex();
        check(
          () => mathDocumentFromLatex(latex),
          because: 'U+${code.toRadixString(16)} $name -> $latex',
        ).returnsNormally();
        checkSameDimensions(document, latex);
      }
    });

    test('unicode host names render like their canonical LaTeX', () {
      for (final name in <String>['∑', '©', '∞', '→', 'π', 'é', 'Ω']) {
        final document = _document(name);
        checkSameDimensions(document, document.toLatex());
      }
    });

    test('unbraced operatorname keeps its argument', () {
      for (final source in <String>[
        r'\operatorname a',
        r'\operatorname* a',
        r'\operatornamewithlimits a',
      ]) {
        final decoded = mathDocumentFromLatex(source);
        check(decoded.root.children.length, because: source).equals(1);
        final node = decoded.root.children.single;
        if (node is FunctionNode) {
          check(node.name, because: source).equals('a');
        } else {
          check(node, because: source).isA<RawLatexNode>();
        }
        checkSameDimensions(decoded, source);
      }
    });

    test('whitespace before the operatorname body keeps the name', () {
      for (final (source, name) in <(String, String)>[
        (r'\operatorname {lim sup}', 'lim sup'),
        (r'\operatorname {a b}', 'a b'),
        (r'\operatorname {sgn}', 'sgn'),
      ]) {
        final decoded = mathDocumentFromLatex(source);
        final node = decoded.root.children.single;
        check(node, because: source).isA<FunctionNode>();
        check((node as FunctionNode).name, because: source).equals(name);
        check(
          decoded.toLatex(),
          because: source,
        ).equals('\\operatorname{$name}');
        checkSameDimensions(decoded, source);
      }
    });

    test('a nested unrepresentable operatorname stays one raw atom', () {
      const source = r'\operatorname{\operatornamewithlimits{a}}';
      final decoded = mathDocumentFromLatex(source);
      check(decoded.root.children.length).equals(1);
      final node = decoded.root.children.single;
      check(node).isA<RawLatexNode>();
      check((node as RawLatexNode).latex).equals(source);
      check(decoded.toLatex()).equals(source);
      checkSameDimensions(decoded, source);
    });

    test('a limits modifier keeps the whole scripted operatorname raw', () {
      for (final source in <String>[
        r'\operatorname{a}\limits_x',
        r'\operatorname{a}\nolimits_x',
      ]) {
        final decoded = mathDocumentFromLatex(source);
        check(decoded.root.children.length, because: source).equals(1);
        final node = decoded.root.children.single;
        check(node, because: source).isA<RawLatexNode>();
        check((node as RawLatexNode).latex, because: source).equals(source);
        check(decoded.toLatex(), because: source).equals(source);
        checkSameDimensions(decoded, source);
      }
    });

    test('built-in function names keep the short spelling', () {
      for (final name in <String>['sin', 'cos', 'tan', 'log', 'ln', 'exp']) {
        final latex = _document(name).toLatex();
        check(latex, because: name).equals('\\$name');
        final decoded = mathDocumentFromLatex(latex);
        check(decoded.root.children.single).isA<FunctionNode>();
        check((decoded.root.children.single as FunctionNode).name).equals(name);
      }
    });

    test('operatorname from Desmos decodes to a function node', () {
      const source = r'\operatorname{mod}\left(x,3\right)';
      final decoded = mathDocumentFromLatex(source);
      final function = decoded.root.children.first;
      check(function).isA<FunctionNode>();
      check((function as FunctionNode).name).equals('mod');
      check(decoded.toLatex()).equals(source);
    });

    test('operatorname the codec cannot represent stays verbatim', () {
      const sources = <String>[
        r'\operatorname*{argmax}_x',
        r'\operatorname{\alpha}',
        r'\operatorname{a^b}',
        r'\operatorname{}',
      ];
      for (final source in sources) {
        final decoded = mathDocumentFromLatex(source);
        check(decoded.root.children.first, because: source).isA<RawLatexNode>();
        check(decoded.toLatex(), because: source).equals(source);
      }
    });

    test('nested braces keep one exact raw operatorname', () {
      const source = r'\operatorname{a{b}}';
      final decoded = mathDocumentFromLatex(source);
      check(decoded.root.children.length).equals(1);
      final node = decoded.root.children.single;
      check(node).isA<RawLatexNode>();
      check((node as RawLatexNode).latex).equals(source);
      check(decoded.toLatex()).equals(source);
    });

    test('a scripted starred operatorname keeps one raw base', () {
      const source = r'\operatorname*{argmax}_x';
      final decoded = mathDocumentFromLatex(source);
      check(decoded.root.children.length).equals(2);
      final base = decoded.root.children.first;
      check(base).isA<RawLatexNode>();
      check((base as RawLatexNode).latex).equals(r'\operatorname*{argmax}');
      check(decoded.root.children[1]).isA<ScriptNode>();
      check(decoded.toLatex()).equals(source);
    });

    test('two operatornames keep their own source position', () {
      const source = r'\operatorname{tr}(AB)=\operatorname{tr}(BA)';
      final decoded = mathDocumentFromLatex(source);
      check(decoded.root.children.whereType<FunctionNode>().length).equals(2);
      check(decoded.toLatex()).equals(source);
    });

    test('an unrepresentable operatorname does not widen to its parent', () {
      final fraction = mathDocumentFromLatex(r'\frac{\operatorname{}}{x}');
      final fractionNode = fraction.root.children.single;
      check(fractionNode).isA<FractionNode>();
      final numerator =
          (fractionNode as FractionNode).numerator.children.single;
      check(numerator).isA<RawLatexNode>();
      final numeratorRaw = numerator as RawLatexNode;
      check(numeratorRaw.latex).equals(r'\operatorname{}');
      check(numeratorRaw.latex.contains(r'\frac')).isFalse;

      final radical = mathDocumentFromLatex(r'\sqrt{\operatorname{}}');
      final radicalNode = radical.root.children.single;
      check(radicalNode).isA<RadicalNode>();
      check(
        (radicalNode as RadicalNode).radicand.children.single,
      ).isA<RawLatexNode>();

      final mixed = mathDocumentFromLatex(r'\operatorname{} \ne x');
      check(mixed.root.children.length).equals(3);
      check(mixed.root.children[0]).isA<RawLatexNode>();
      check(mixed.root.children[1]).isA<SymbolNode>();
      check(mixed.root.children[2]).isA<SymbolNode>();
    });

    test('invalid names are rejected at construction', () {
      for (final name in <String>[
        '',
        'a}b',
        r'a\b',
        'a\nb',
        'a\tb',
        '\x7f',
        '\u0085',
        '\u00a0',
        'a\u00a0b',
        'a\u0332',
        'a\u0338',
        '\u0301a',
        'a\u200bb',
        'a\u2028b',
        ' sin',
        'sin ',
        ' ',
        'a  b',
        'a%b',
        'a#b',
        'a&b',
        r'a$b',
        'a^b',
        'a_b',
        'a~b',
      ]) {
        check(
          () => FunctionNode(id: 'f', name: name),
          because: _visible(name),
        ).throws<ArgumentError>();
      }
    });
  });
}

String _visible(String value) =>
    value.replaceAll('\\', r'\\').replaceAll('\n', r'\n');
