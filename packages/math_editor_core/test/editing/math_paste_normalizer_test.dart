import 'dart:convert';

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

const List<String> _desmosPlain = <String>[
  r'y=\sin\left(x\right)',
  r'x^{2}+y^{2}=9',
  r'y=\frac{1}{2\ \sqrt{\left(x\right)+\pi}}',
  r'y=\operatorname{mod}\left(x,3\right)',
  r'y\sim2x+1',
];

const String _geogebraSingle = 'f: y = sin(x)';
const String _geogebraMulti = 'eq1: x² + y² = 9\nf: y = sin(x)';

const String _geogebraXml =
    '<expression label="f" exp="f: y = sin(x)" type="function"/>\n'
    '<element type="function" label="f">\n'
    '<matrix A0="1" A1="1" A2="-9" A3="0" A4="0" A5="0"/>\n'
    '</element>\n'
    '<expression label="eq1" exp="x^(2) + y^(2) = 9" type="conic"/>\n'
    '<element type="conic" label="eq1"><show object="true"/></element>';

void _expectNoRaw(MathDocument document, {required String because}) {
  final raw = <String>[];
  void visit(MathSlot slot) {
    for (final node in slot.children) {
      if (node is RawLatexNode) raw.add(node.latex);
      for (final child in node.slots) {
        visit(child);
      }
    }
  }

  visit(document.root);
  check(raw, because: because).isEmpty;
}

void _expectStructured(String latex, {required String because}) {
  final document = mathDocumentFromLatex(latex);
  _expectNoRaw(document, because: because);
  check(document.root.children, because: because).isNotEmpty;
}

void main() {
  group('Desmos LaTeX', () {
    test('every captured payload decodes without a raw fallback', () {
      for (final source in _desmosPlain) {
        final normalized = MathPasteNormalizer.normalize(source);
        check(normalized.source, because: source).equals(MathPasteSource.latex);
        check(normalized.expressions.length, because: source).equals(1);
        _expectStructured(normalized.expressions.single, because: source);
      }
    });

    test('control spaces do not become raw atoms', () {
      const source = r'y=\frac{1}{2\ \sqrt{\left(x\right)+\pi}}';
      final normalized = MathPasteNormalizer.normalize(
        source,
      ).expressions.single;
      check(normalized.contains(r'\ ')).isFalse;
      _expectStructured(normalized, because: source);
    });

    test('function, delimiter and relation shapes stay structured', () {
      final sin = mathDocumentFromLatex(
        MathPasteNormalizer.normalize(
          r'y=\sin\left(x\right)',
        ).expressions.single,
      );
      check(sin.root.children[2]).isA<FunctionNode>();
      check(sin.root.children[3]).isA<DelimiterNode>();

      final relation = mathDocumentFromLatex(
        MathPasteNormalizer.normalize(r'y\sim2x+1').expressions.single,
      );
      check(
        relation.root.children.whereType<SymbolNode>().map(
          (node) => node.value,
        ),
      ).contains(r'\sim');
    });
  });

  group('GeoGebra plain text', () {
    test('single labelled rows strip the label and normalize functions', () {
      final normalized = MathPasteNormalizer.normalize(_geogebraSingle);
      check(normalized.source).equals(MathPasteSource.geogebraPlainText);
      check(normalized.expressions.length).equals(1);
      final latex = normalized.expressions.single;
      check(latex).contains(r'\sin');
      check(latex).contains(r'\left(');
      _expectStructured(latex, because: _geogebraSingle);
      final document = mathDocumentFromLatex(latex);
      check(document.root.children.whereType<FunctionNode>().length).equals(1);
      check(document.root.children.whereType<DelimiterNode>().length).equals(1);
    });

    test('multi-object rows split in order and canonicalize superscripts', () {
      final normalized = MathPasteNormalizer.normalize(_geogebraMulti);
      check(normalized.source).equals(MathPasteSource.geogebraPlainText);
      check(normalized.expressions.length).equals(2);
      check(normalized.expressions[0]).contains('^{2}');
      check(normalized.expressions[1]).contains(r'\sin');
      for (final latex in normalized.expressions) {
        _expectStructured(latex, because: latex);
      }
    });

    test('the canonical failing case x² + y² = 9 is structured', () {
      final latex = MathPasteNormalizer.normalize(
        'eq1: x² + y² = 9',
      ).expressions.single;
      final document = mathDocumentFromLatex(latex);
      _expectNoRaw(document, because: latex);
      check(document.root.children.whereType<ScriptNode>().length).equals(2);
    });
  });

  group('GeoGebra web XML', () {
    test('reads only expression exp values and ignores graphics XML', () {
      final normalized = MathPasteNormalizer.fromGeoGebraClipboard(
        _geogebraXml,
      );
      check(normalized.source).equals(MathPasteSource.geogebraXml);
      check(normalized.expressions.length).equals(2);
      check(normalized.expressions[0]).contains(r'\sin');
      check(normalized.expressions[1]).contains('^{2}');
      check(normalized.expressions.join().contains('matrix')).isFalse;
    });

    test('keeps a LaTeX-looking expression value', () {
      final normalized = MathPasteNormalizer.fromGeoGebraClipboard(
        '<expression label="f" exp="f: y=\\theta"/>',
      );
      check(normalized.expressions.single).equals(r'y=\theta');
    });

    test('accepts the ggbpastedata base64 percent-encoded payload', () {
      final encoded =
          'ggbpastedata'
          '${base64.encode(utf8.encode(Uri.encodeComponent(_geogebraXml)))}';
      final normalized = MathPasteNormalizer.fromGeoGebraClipboard(encoded);
      check(normalized.expressions.length).equals(2);
      check(normalized.expressions[0]).contains(r'\sin');
      check(normalized.expressions[1]).contains('^{2}');
    });
  });

  group('LaTeX paste regressions', () {
    test('matrix row separators survive normalization', () {
      const source = r'\begin{matrix}a & b \\ c & d\end{matrix}';
      final latex = MathPasteNormalizer.normalize(source).expressions.single;
      check(latex).equals(source);
      final document = mathDocumentFromLatex(latex);
      final matrix = document.root.children.single as MatrixNode;
      check(matrix.rows.length).equals(2);
      check(matrix.rows.first.length).equals(2);
      check(matrix.rows.last.length).equals(2);
    });

    test('cases row separators survive normalization', () {
      const source = r'\begin{cases}x & x>0 \\ -x & x\le 0\end{cases}';
      final latex = MathPasteNormalizer.normalize(source).expressions.single;
      check(latex).equals(source);
      final document = mathDocumentFromLatex(latex);
      final matrix = document.root.children.single as MatrixNode;
      check(matrix.rows.length).equals(2);
    });

    test('a control space is still removed', () {
      final latex = MathPasteNormalizer.normalize(r'a\ b').expressions.single;
      check(latex).equals('a b');
    });

    test('labelled LaTeX rows are not escaped', () {
      for (final (source, expected) in <(String, String)>[
        ('eq1: y=\\theta', r'y=\theta'),
        ('f: y=\\frac{1}{2}', r'y=\frac{1}{2}'),
      ]) {
        final latex = MathPasteNormalizer.normalize(source).expressions.single;
        check(latex, because: source).equals(expected);
        _expectStructured(latex, because: source);
      }
    });

    test('a parenthesized radical becomes one radical', () {
      const source = '√(x+1)';
      final latex = MathPasteNormalizer.normalize(source).expressions.single;
      check(latex).equals(r'\sqrt{x+1}');
      final document = mathDocumentFromLatex(latex);
      check(document.root.children.single).isA<RadicalNode>();
    });
  });

  group('payload detection', () {
    test('recognises the captured calculator payloads', () {
      for (final source in <String>[
        ..._desmosPlain,
        _geogebraSingle,
        _geogebraMulti,
        _geogebraXml,
        'x² + y² = 9',
        'x^{2}+y^{2}=9',
        // Plain-calculator spellings.
        'sqrt(16)',
        'x^12',
        'sin(x)',
      ]) {
        check(
          MathPasteNormalizer.looksLikeCalculatorPayload(source),
          because: source,
        ).isTrue;
      }
    });

    test('plain math fragments keep the normal paste path', () {
      for (final source in <String>['(x+1)', 'a_b', 'x^2', r'\frac{a}{b}']) {
        check(
          MathPasteNormalizer.looksLikeCalculatorPayload(source),
          because: source,
        ).equals(source.contains('\\'));
      }
    });
  });

  group('balanced parentheses', () {
    test('a balanced plain pair canonicalizes to a DelimiterNode', () {
      final latex = MathPasteNormalizer.normalize('(x+1)').expressions.single;
      check(latex).equals(r'\left(x+1\right)');
      final document = mathDocumentFromLatex(latex);
      check(document.root.children.single).isA<DelimiterNode>();
    });

    test('nested balanced pairs all canonicalize', () {
      final latex = MathPasteNormalizer.normalize(
        '((x)+(y))',
      ).expressions.single;
      final document = mathDocumentFromLatex(latex);
      var delimiters = 0;
      void visit(MathSlot slot) {
        for (final node in slot.children) {
          if (node is DelimiterNode) delimiters++;
          for (final child in node.slots) {
            visit(child);
          }
        }
      }

      visit(document.root);
      check(delimiters).equals(3);
    });

    test('sized delimiters are never given a second left/right pair', () {
      for (final source in <String>[
        r'\bigl(x\bigr)',
        r'\Bigl( x \Bigr)',
        r'\biggl( x \biggr)',
        r'\left(x\right)',
      ]) {
        check(
          MathPasteNormalizer.canonicalizePastedParens(source),
          because: source,
        ).equals(source);
      }
    });

    test('parentheses inside text groups are not rewritten', () {
      for (final source in <String>[
        r'\text{(a)}',
        r'\textbf{(a)}',
        r'\operatorname{(a)}',
      ]) {
        final latex = MathPasteNormalizer.normalize(source).expressions.single;
        check(latex, because: source).equals(source);
      }
      final document = mathDocumentFromLatex(r'\text{(a)}');
      _expectNoRaw(document, because: r'\text{(a)}');
      check(document.root.children.single).isA<TextNode>();
    });

    test('unbalanced input stays flat symbols', () {
      for (final source in <String>['x+1)', '(x+1', '(x)+1)']) {
        final latex = MathPasteNormalizer.normalize(source).expressions.single;
        check(latex, because: source).equals(source);
        final document = mathDocumentFromLatex(latex);
        check(
          document.root.children.whereType<DelimiterNode>(),
          because: source,
        ).isEmpty;
      }
    });
  });

  group('regressions', () {
    test('multi-digit radicals consume the complete numeric token', () {
      for (final (source, expected) in <(String, String)>[
        ('√16+1', r'\sqrt{16}+1'),
        ('√0.25', r'\sqrt{0.25}'),
        ('√9x', r'\sqrt{9}x'),
        ('√ 16', r'\sqrt{16}'),
        ('sqrt(16)', r'\sqrt{16}'),
        ('sqrt16', r'\sqrt{16}'),
        ('√(16)', r'\sqrt{16}'),
      ]) {
        final latex = MathPasteNormalizer.normalize(source).expressions.single;
        check(latex, because: source).equals(expected);
        _expectStructured(latex, because: source);
        final document = mathDocumentFromLatex(latex);
        check(document.root.children.first, because: source).isA<RadicalNode>();
      }
      // The whole number is the radicand, not `\sqrt{1}6`.
      final sixteen = mathDocumentFromLatex(
        MathPasteNormalizer.normalize('√16').expressions.single,
      );
      final radical = sixteen.root.children.single as RadicalNode;
      check(
        radical.radicand.children
            .map((node) => (node as SymbolNode).value)
            .toList(),
      ).deepEquals(<String>['1', '6']);
    });

    test('mixed Unicode plain math converts every token once', () {
      final sin = MathPasteNormalizer.normalize('sin(π/2)').expressions.single;
      check(sin).contains(r'\sin');
      check(sin).contains(r'\pi');
      _expectStructured(sin, because: sin);
      final sinDocument = mathDocumentFromLatex(sin);
      check(
        sinDocument.root.children.whereType<FunctionNode>().length,
      ).equals(1);

      final inequality = MathPasteNormalizer.normalize(
        'x²≤4',
      ).expressions.single;
      check(inequality).contains('^{2}');
      check(inequality).contains(r'\le');
      check(inequality.contains('²')).isFalse;
      _expectStructured(inequality, because: inequality);
      final inequalityDocument = mathDocumentFromLatex(inequality);
      check(
        inequalityDocument.root.children.whereType<ScriptNode>().length,
      ).equals(1);
    });

    test('protected text survives while scripts outside it convert', () {
      final latex = MathPasteNormalizer.normalize(
        r'\text{πx}²',
      ).expressions.single;
      check(latex).equals(r'\text{πx}^{2}');
      _expectStructured(latex, because: latex);
      final document = mathDocumentFromLatex(latex);
      check(document.root.children.first).isA<TextNode>();
    });

    test('valid TeX rows stay literal', () {
      for (final source in <String>[
        r'\frac{x^12}{2}',
        r'x^{12}',
        r'\sqrt{16}',
      ]) {
        final latex = MathPasteNormalizer.normalize(source).expressions.single;
        check(latex, because: source).equals(source);
      }
    });

    test('GeoGebra extraction reads only expression start-tag exp values', () {
      final normalized = MathPasteNormalizer.normalize(
        '<element exp="999"/><expression exp="2+3"/>',
      );
      check(normalized.source).equals(MathPasteSource.geogebraXml);
      check(normalized.expressions).deepEquals(<String>['2+3']);

      final withDataExp = MathPasteNormalizer.fromGeoGebraClipboard(
        '<expression-extra exp="777"/><expression data-exp="999" ns:exp="8" exp="2+3"/>',
      );
      check(withDataExp.expressions).deepEquals(<String>['2+3']);

      final elementOnly = MathPasteNormalizer.fromGeoGebraClipboard(
        '<element exp="999"/>',
      );
      check(elementOnly.expressions).isEmpty;
    });

    test('plain calculator detection matches the normalizer policy', () {
      for (final source in <String>['sqrt(16)', 'sqrt16', 'x^12', 'x^(2)']) {
        check(
          MathPasteNormalizer.looksLikeCalculatorPayload(source),
          because: source,
        ).isTrue;
      }
      for (final source in <String>['x^2', 'a_b', '(x+1)']) {
        check(
          MathPasteNormalizer.looksLikeCalculatorPayload(source),
          because: source,
        ).isFalse;
      }
      check(
        MathPasteNormalizer.normalize('x^12').expressions.single,
      ).equals(r'x^{12}');
      check(
        MathPasteNormalizer.normalize('x^12y').expressions.single,
      ).equals(r'x^{12}y');
      check(
        MathPasteNormalizer.normalize('x^0.5y').expressions.single,
      ).equals(r'x^{0.5}y');
      check(
        MathPasteNormalizer.normalize('x^(2)').expressions.single,
      ).equals(r'x^{2}');
      check(
        MathPasteNormalizer.normalize(r'x^{12}').expressions.single,
      ).equals(r'x^{12}');
    });
  });
}
