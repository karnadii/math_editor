/// The LaTeX a document publishes can always be decoded again.
///
/// Hosts store `document.toLatex()`. An edit that produced a source the codec
/// rejects would lose the saved formula, so these cases cover the shapes that
/// did.
library;

import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

SymbolNode _symbol(String id, String value) =>
    SymbolNode(id: id, value: value, kind: SymbolKind.variable);

MathSlot _slot(String prefix, List<String> values) => MathSlot(<MathNode>[
  for (var i = 0; i < values.length; i++) _symbol('$prefix$i', values[i]),
]);

String _encode(List<MathNode> nodes) =>
    MathDocument(root: MathSlot(nodes)).toLatex();

/// Checks that [latex] decodes and is already in its canonical spelling.
void _checkReopens(String latex) {
  check(mathDocumentFromLatex(latex).toLatex(), because: latex).equals(latex);
}

/// Every document reached by deleting one atom of [slot], at any depth.
Iterable<MathSlot> _withoutEachAtom(MathSlot slot) sync* {
  for (var i = 0; i < slot.children.length; i++) {
    yield slot.replaceRange(i, i + 1, const <MathNode>[]);
    final node = slot.children[i];
    for (var s = 0; s < node.slots.length; s++) {
      for (final inner in _withoutEachAtom(node.slots[s])) {
        yield slot.replaceRange(i, i + 1, <MathNode>[node.withSlot(s, inner)]);
      }
    }
  }
}

void main() {
  group("a typed ' ", () {
    test('after a superscript gets its own base', () {
      final latex = _encode(<MathNode>[
        _symbol('x', 'x'),
        ScriptNode(id: 's', superscript: _slot('two', <String>['2'])),
        _symbol('p', "'"),
      ]);
      check(latex).equals("x^2{}'");
      _checkReopens(latex);
    });

    test('stays attached to a plain base and to a subscript', () {
      check(
        _encode(<MathNode>[_symbol('x', 'x'), _symbol('p', "'")]),
      ).equals("x'");
      check(
        _encode(<MathNode>[
          _symbol('x', 'x'),
          ScriptNode(id: 's', subscript: _slot('one', <String>['1'])),
          _symbol('p', "'"),
        ]),
      ).equals("x_1'");
    });

    test('run after a superscript is one script', () {
      final latex = _encode(<MathNode>[
        _symbol('x', 'x'),
        ScriptNode(id: 's', superscript: _slot('two', <String>['2'])),
        _symbol('p', "'"),
        _symbol('q', "'"),
      ]);
      check(latex).equals("x^2{}''");
      _checkReopens(latex);
    });

    test('after a big operator does not become its limit', () {
      final latex = _encode(<MathNode>[
        BigOpNode(
          id: 'sum',
          operator: r'\sum',
          upper: _slot('n', <String>['n']),
        ),
        _symbol('p', "'"),
      ]);
      check(latex).equals(r"\sum^n{}'");
      _checkReopens(latex);
    });

    test('first in a slot is canonical at once', () {
      final latex = _encode(<MathNode>[
        FractionNode(
          id: 'f',
          numerator: _slot('p', <String>["'"]),
          denominator: MathSlot.empty,
        ),
        ScriptNode(id: 's', superscript: _slot('q', <String>["'"])),
      ]);
      check(latex).equals(r"\frac{{}'}{}^{{}'}");
      _checkReopens(latex);
    });

    test('inside text is only an apostrophe', () {
      check(
        _encode(<MathNode>[
          TextNode(
            id: 't',
            body: MathSlot(<MathNode>[
              for (final (index, value) in <String>["'", 'i', "'"].indexed)
                SymbolNode(id: '$index', value: value, kind: SymbolKind.text),
            ]),
          ),
        ]),
      ).equals(r"\text{'i'}");
    });
  });

  test('text characters outside a text body keep their escapes', () {
    for (final character in <String>['%', '#', r'$', '&', '_', '^', '~', ' ']) {
      final latex = _encode(<MathNode>[
        FractionNode(
          id: 'f',
          numerator: MathSlot(<MathNode>[
            SymbolNode(id: 'c', value: character, kind: SymbolKind.text),
          ]),
          denominator: _slot('x', <String>['x']),
        ),
      ]);
      _checkReopens(latex);
    }
    check(
      _encode(<MathNode>[
        SymbolNode(id: 'c', value: '%', kind: SymbolKind.text),
      ]),
    ).equals(r'\text{\%}');
  });

  test('a script after a verbatim atom that ends in one gets a base', () {
    for (final (raw, expected) in <(String, String)>[
      (r'{ab}^2', r"{ab}^2{}^3{ab}^2{}'"),
      (r'{ab}', r"{ab}^3{ab}'"),
      (
        r'\left(\begin{aligned}a^2\end{aligned}\right)',
        r'\left(\begin{aligned}a^2\end{aligned}\right)^3'
            r"\left(\begin{aligned}a^2\end{aligned}\right)'",
      ),
    ]) {
      final latex = _encode(<MathNode>[
        RawLatexNode(id: 'r', latex: raw),
        ScriptNode(id: 's', superscript: _slot('three', <String>['3'])),
        RawLatexNode(id: 'r2', latex: raw),
        _symbol('p', "'"),
      ]);
      check(latex).equals(expected);
      _checkReopens(latex);
    }
  });

  test('primes in the limits of a big operator are published in full', () {
    final latex = _encode(<MathNode>[
      BigOpNode(
        id: 'lim',
        operator: r'\lim',
        lower: _slot('p', <String>[r'\prime']),
        upper: _slot('q', <String>[r'\prime', r'\prime']),
      ),
    ]);
    check(latex).equals(r'\lim_{\prime}^{\prime\prime}');
    check(() => mathDocumentFromLatex(latex)).returnsNormally();
  });

  test('a root index that starts with an empty base stays readable', () {
    final latex = _encode(<MathNode>[
      RadicalNode(
        id: 'r',
        index: MathSlot(<MathNode>[
          ScriptNode(id: 's', superscript: _slot('a', <String>['a', 'b'])),
        ]),
        radicand: _slot('x', <String>['x']),
      ),
    ]);
    check(latex).equals(r'\sqrt[{{}^{ab}}]{x}');
    _checkReopens(latex);
  });

  test('not-equal has the same spelling before and after loading', () {
    check(_encode(<MathNode>[_symbol('ne', r'\ne')])).equals(r'\neq');
    check(mathDocumentFromLatex(r'a\ne b').toLatex()).equals(r'a\neq b');
  });

  group('deleting any atom of a loaded formula leaves one that loads', () {
    for (final source in <String>[
      r'\frac{\left(\begin{aligned}a&=b\\c&=d\end{aligned}\right)^2}{2}',
      r'\sqrt{\left\{\begin{aligned}a&=b\end{aligned}\right._i}',
      r'\frac{1}{\left(\begin{array}{c}1\end{array}\right)_i^2}',
      r'\frac{\substack{a\\b}^2}{2}',
      r'\sum_{\substack{a\\b}}^{n}k',
      r'\tfrac12 a',
      r'\bar x^2',
      r'\genfrac(){0pt}{}{a}{b}^2',
      r"\frac{\lim'^2}{2}",
      r'\sqrt[x^{\overrightarrow{AB}}]{2}',
      r'\frac{{a\atop b}}{c}',
    ]) {
      test(source, () {
        final document = mathDocumentFromLatex(source);
        for (final slot in _withoutEachAtom(document.root)) {
          final latex = MathDocument(root: slot).toLatex();
          check(
            () => mathDocumentFromLatex(latex),
            because: '$source -> $latex',
          ).returnsNormally();
        }
      });
    }
  });
}
