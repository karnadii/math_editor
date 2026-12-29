import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:math_editor_core/src/katex_bridge/soft_wrap_marker.dart';
import 'package:test/test.dart';

final _reactionTranslation = ChemistryTranslator.translateBody(
  '2H2 + O2 -> 2H2O',
);

const _supportedBodies = <String>[
  'H',
  'He',
  'Na',
  'H2O',
  'C6H12O6',
  'Ca(OH)2',
  'Al2(SO4)3',
  'K4(ON(SO3)2)2',
  'CH3CH2OH',
  '((CH3)2CH)2O',
  '2H2O',
  '12NaCl',
  '2H2 + O2 -> 2H2O',
  'H^+ + OH^- -> H2O',
  'Na^+',
  'Cl^-',
  'Ca^{2+}',
  'Fe^{3+}',
  'SO4^{2-}',
  'NH4^+',
  'H^{+}',
  'H^{-}',
  'H^{+2}',
  'H^{-2}',
  'H^{12+}',
  'H2O(l)',
  'CO2(g)',
  'NaCl(s)',
  'OH^-(aq)',
  'Fe^{3+}(aq)',
  'Fe(aq)^{3+}',
  'H-O-H',
  'O=C=O',
  'C#N',
  'H:O',
  'CuSO4.5H2O',
  'CuSO4·5H2O',
  'CuSO4*5H2O',
  'H2O.H2O',
  'H2O <-> H2O',
  'H2O <=> H2O',
  'H2O → H2O',
  'H2O ↔ H2O',
  'H2O ⇌ H2O',
  r'H2O \rightarrow H2O',
  r'H2O \leftrightarrow H2O',
  r'H2O \rightleftharpoons H2O',
  ' \t2 H 2 \n + O2 -> \n H2O ',
  'Fe ^ { 2 + } ( aq )',
  'CuSO4 . 5 H2O',
];

String _renderOracle(String source) {
  final prepared = ChemistryPreprocessor.prepare(source);
  final output = StringBuffer();
  var cursor = 0;
  for (final entry in prepared.sources.entries) {
    if (entry.key < cursor) continue;
    final chemistry = entry.value;
    output.write(source.substring(cursor, entry.key));
    output.write(
      chemistry.supported
          ? ChemistryTranslator.translateBody(chemistry.body)
          : '\\text{${escapeLatexText(chemistry.latex)}}',
    );
    cursor = entry.key + chemistry.latex.length;
  }
  output.write(source.substring(cursor));
  return output.toString();
}

List<String> _glyphs(BoxNode box) {
  final glyphs = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text):
        glyphs.add(text);
      case HBoxNode(:final children):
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
  return glyphs;
}

String _boxSignature(BoxNode box) {
  final output = StringBuffer();
  void visit(BoxNode node, int depth) {
    if (depth > 24) return;
    // Source-id wrappers and single-child layout wrappers do not change the
    // rendered tree. Preserve every multi-atom grouping and spacing decision.
    if (node is HBoxNode && node.children.length == 1) {
      visit(node.children.single, depth);
      return;
    }
    if (node is SpanNode && node.children.length == 1) {
      visit(node.children.single, depth);
      return;
    }
    output.write('(');
    switch (node) {
      case GlyphNode(:final text, :final font, :final size):
        output.write(
          'G:${text.codeUnits.join(',')}|${font.fontName}|'
          '${size.toStringAsFixed(3)}',
        );
      case HBoxNode(:final children):
      case SpanNode(:final children):
        output.write('H');
        for (final child in children) {
          visit(child, depth + 1);
        }
      case VListNode(:final positions):
        output.write('V');
        for (final position in positions) {
          output.write('@${position.shift.toStringAsFixed(3)}');
          visit(position.box, depth + 1);
        }
      case EncloseNode(:final child):
        output.write('E');
        visit(child, depth + 1);
      case KernNode(:final width):
        output.write('K:${width.toStringAsFixed(3)}');
      case RuleNode():
        output.write('R');
      case SvgPathNode():
        output.write('P');
      case ImageNode():
        output.write('I');
      case TextRunNode(:final text):
        output.write('T($text)');
      case _:
        break;
    }
    output.write(')');
  }

  visit(box, 0);
  return output.toString();
}

void _checkBoxParity(
  BoxNode actual,
  BoxNode expected, {
  required String because,
}) {
  check(actual.width, because: because).isCloseTo(expected.width, 1e-6);
  check(actual.height, because: because).isCloseTo(expected.height, 1e-6);
  check(actual.depth, because: because).isCloseTo(expected.depth, 1e-6);
  check(
    _boxSignature(actual),
    because: because,
  ).equals(_boxSignature(expected));
}

List<String> _sourceIds(BoxNode box) {
  final result = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case SpanNode(:final sourceId, :final children):
        if (sourceId != null) result.add(sourceId.toString());
        for (final child in children) {
          visit(child);
        }
      case HBoxNode(:final children):
        for (final child in children) {
          visit(child);
        }
      case VListNode(:final positions):
        for (final position in positions) {
          visit(position.box);
        }
      case EncloseNode(:final child):
        visit(child);
      case GlyphNode():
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

List<int> _markerBoundaries(List<ParseNode> nodes) => <int>[
  for (final node in nodes)
    if (node is HtmlParseNode)
      ?SoftWrapMarker.parseBoundaryIndex(node.attributes['id']),
];

void main() {
  group('chemistry lowering translator oracle', () {
    for (final body in _supportedBodies) {
      test('lowered box matches translated KaTeX: $body', () {
        final source = '\\ce{$body}';
        final document = LatexCodec.decode(source);
        check(document.root.children.single).isA<ChemistryNode>();

        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox(ChemistryTranslator.translateBody(body));
        _checkBoxParity(actual, expected, because: source);
        check(
          _sourceIds(
            actual,
          ).where((id) => id == document.root.children.single.id),
        ).length.equals(1);
      });
    }

    for (final source in <String>[
      r'\frac{\ce{H2O}+x}{\ce{Fe^{3+}}}',
      r'x^{\ce{H2O}}_{\ce{NaCl}}',
      r'\begin{pmatrix}\ce{H2O}&\ce{Fe^{3+}}\\\ce{O2}&x\end{pmatrix}',
      r'\left(\ce{H2O}\right)',
      r'\mathbf{x}+\ce{H2O}',
      r'\ce{H2O}\ce{O2}',
      r'x_i^2+\ce{H2O}',
      r'\frac{x_i^2+\ce{2H2 + O2 -> 2H2O}}{\mathbf{y}}',
      r'x_i^2+\ce{H2O(solid)}',
      r'x_i^2+\ce{H2O + \ce{O2}}',
    ]) {
      test('nested/mixed lowered box matches translated KaTeX: $source', () {
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox(_renderOracle(source));
        _checkBoxParity(actual, expected, because: source);
        _checkBoxParity(
          renderToBox(_renderOracle(document.toLatex())),
          expected,
          because: 'encoded $source',
        );
      });
    }
  });

  group('group-only chemistry lowering', () {
    final translation = ChemistryTranslator.translateBody('(H2O)(O2)');

    test('adjacent parenthesized groups keep one representative source id', () {
      const source = r'\ce{(H2O)(O2)}';
      final document = LatexCodec.decode(source);
      final nodes = KatexLowering.lower(document);
      final actual = renderNodesToBox(nodes);
      final expected = renderToBox(translation);

      check(nodes.length).equals(2);
      check(nodes.first).isA<LeftRightParseNode>();
      check((nodes.first as LeftRightParseNode).left).equals('(');
      check((nodes.first as LeftRightParseNode).right).equals(')');
      _checkBoxParity(actual, expected, because: source);
      final chemistry = document.root.children.single;
      check(
        _sourceIds(actual).where((id) => id == chemistry.id),
      ).length.equals(1);
    });

    test('nested grouped chemistry keeps parity and its source id', () {
      const source = r'\frac{\ce{(H2O)(O2)}}{x}';
      final document = LatexCodec.decode(source);
      final actual = renderNodesToBox(KatexLowering.lower(document));
      final expected = renderToBox('\\frac{$translation}{x}');

      _checkBoxParity(actual, expected, because: source);
      final fraction = document.root.children.single as FractionNode;
      final chemistry = fraction.numerator.children.single;
      check(
        _sourceIds(actual).where((id) => id == chemistry.id),
      ).length.equals(1);
    });
  });

  group('scripted chemistry lowering', () {
    for (final script in <String>['_n', '^2']) {
      test('reaction body $script matches a direct braced-group render', () {
        final source = '\\ce{2H2 + O2 -> 2H2O}$script';
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox('{$_reactionTranslation}$script');

        _checkBoxParity(actual, expected, because: source);
        final chemistry = document.root.children[0];
        check(
          _sourceIds(actual).where((id) => id == chemistry.id),
        ).length.equals(1);
      });

      test('later adjacent reaction $script matches direct KaTeX', () {
        final source = '\\ce{H2O}\\ce{2H2 + O2 -> 2H2O}$script';
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox(
          '${ChemistryTranslator.translateBody('H2O')}'
          '{$_reactionTranslation}$script',
        );

        _checkBoxParity(actual, expected, because: source);
        final children = document.root.children;
        check(children.length).equals(3);
        check(children[0]).isA<ChemistryNode>();
        check(children[1]).isA<ChemistryNode>();
        check(children[2]).isA<ScriptNode>();
        check(
          _sourceIds(actual).where((id) => id == children[1].id),
        ).length.equals(1);
      });
    }

    test('scripted base has an outer id and an untagged atomic group', () {
      final document = LatexCodec.decode(r'\ce{2H2 + O2 -> 2H2O}_n');
      final nodes = KatexLowering.lower(document);

      check(nodes.length).equals(1);
      check(nodes.single).isA<SupSubParseNode>();
      final supsub = nodes.single as SupSubParseNode;
      check(supsub.base).isA<HtmlParseNode>();
      final wrapper = supsub.base! as HtmlParseNode;
      check(wrapper.attributes['id']).equals(document.root.children[0].id);
      check(wrapper.body.length).equals(1);
      check(wrapper.body.single).isA<OrdGroupParseNode>();
      final group = wrapper.body.single as OrdGroupParseNode;
      check(group.body.whereType<HtmlParseNode>()).isEmpty;
    });

    test('unscripted reaction retains the spliced tagged-atom path', () {
      final document = LatexCodec.decode(r'\ce{2H2 + O2 -> 2H2O}');
      final nodes = KatexLowering.lower(document);

      check(nodes.length).isGreaterThan(1);
      check(nodes.whereType<OrdGroupParseNode>()).isEmpty;
      final chemistry = document.root.children.single;
      check(
        _sourceIds(renderNodesToBox(nodes)).where((id) => id == chemistry.id),
      ).length.equals(1);
    });

    test('invalid scripted chemistry retains the literal fallback', () {
      const latex = r'\ce{H2O(solid)}';
      final document = MathDocument(
        root: MathSlot([
          ChemistryNode(id: 'chem', latex: latex),
          ScriptNode(
            id: 'script',
            subscript: MathSlot([
              SymbolNode(id: 'n', value: 'n', kind: SymbolKind.variable),
            ]),
          ),
        ]),
      );
      final actual = renderNodesToBox(KatexLowering.lower(document));
      final expected = renderToBox('\\text{${escapeLatexText(latex)}}_n');

      _checkBoxParity(actual, expected, because: latex);
      check(_sourceIds(actual).where((id) => id == 'chem')).length.equals(1);
      check(document.toLatex()).equals(r'\ce{H2O(solid)}_n');
    });
  });

  group('external chemistry scripts', () {
    final h2o = ChemistryTranslator.translateBody('H2O');
    final o2 = ChemistryTranslator.translateBody('O2');
    for (final source in <String>[
      r'\ce{H2O} ^2',
      '\\ce{H2O}\t ^2',
      '\\ce{H2O}\n ^2',
    ]) {
      test('whitespace before $source keeps direct braced-group parity', () {
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox('{$h2o}^2');

        _checkBoxParity(actual, expected, because: source);
        check(document.toLatex()).equals(r'\ce{H2O}^2');
      });
    }

    test('later adjacent command with whitespace keeps direct parity', () {
      const source = r'\ce{H2O}\ce{O2} ^2';
      final document = LatexCodec.decode(source);
      final actual = renderNodesToBox(KatexLowering.lower(document));
      final expected = renderToBox('$h2o{$o2}^2');

      _checkBoxParity(actual, expected, because: source);
      check(document.toLatex()).equals(r'\ce{H2O}\ce{O2}^2');
    });

    test('loc-less prime keeps direct braced-group parity', () {
      const source = r"\ce{H2O}'";
      final document = LatexCodec.decode(source);
      final actual = renderNodesToBox(KatexLowering.lower(document));
      final expected = renderToBox("{$h2o}'");

      _checkBoxParity(actual, expected, because: source);
      check(document.root.children.last).isA<ScriptNode>();
      check(document.toLatex()).equals(source);
    });
  });

  group('mixed prime and superscript chemistry lowering', () {
    final h2o = ChemistryTranslator.translateBody('H2O');
    final o2 = ChemistryTranslator.translateBody('O2');
    final nacl = ChemistryTranslator.translateBody('NaCl');
    final reaction = ChemistryTranslator.translateBody('2H2 + O2 -> 2H2O');
    for (final entry in <(String, String)>[
      (r"\ce{H2O}'^2", "{$h2o}'^2"),
      (r"\ce{H2O}''^2", "{$h2o}''^2"),
      (r"\ce{H2O}'''^2", "{$h2o}'''^2"),
      (r"\ce{2H2 + O2 -> 2H2O}''^2", "{$reaction}''^2"),
      (
        r"\ce{H2O}'^2\ce{O2}''^2\ce{NaCl}'''^2",
        "{$h2o}'^2{$o2}''^2{$nacl}'''^2",
      ),
    ]) {
      test('mixed script matches direct braced-group KaTeX: ${entry.$1}', () {
        final document = LatexCodec.decode(entry.$1);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox(entry.$2);

        _checkBoxParity(actual, expected, because: entry.$1);
        check(document.toLatex()).equals(entry.$1);
        for (final chemistry
            in document.root.children.whereType<ChemistryNode>()) {
          check(
            _sourceIds(actual).where((id) => id == chemistry.id),
          ).length.equals(1);
        }
      });
    }
  });

  group('chemistry lowering fallback', () {
    for (final latex in <String>[
      r'\ce{H2O(solid)}',
      r'\ce{}',
      r'\ce H2O',
      r'\ce{H2O',
      r'\ce{H2O}+\ce{O2}',
      'not chemistry',
    ]) {
      test('invalid manual chemistry renders literally: $latex', () {
        final document = MathDocument(
          root: MathSlot([ChemistryNode(id: 'chem', latex: latex)]),
        );
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox('\\text{${escapeLatexText(latex)}}');

        _checkBoxParity(actual, expected, because: latex);
        check(_sourceIds(actual).where((id) => id == 'chem')).length.equals(1);
        check(document.toLatex()).equals(latex);
      });
    }

    test('decoded unsupported chemistry stays raw and renders literally', () {
      const source = r'\ce{H2O(solid)}';
      final document = LatexCodec.decode(source);
      check(document.root.children.single).isA<RawLatexNode>();

      final actual = renderNodesToBox(KatexLowering.lower(document));
      final expected = renderToBox('\\text{${escapeLatexText(source)}}');
      _checkBoxParity(actual, expected, because: source);
    });
  });

  group('raw fallbacks render wrapped chemistry', () {
    for (final source in <String>[r'\mathrm{\ce{H2O}}', r'\boxed{\ce{H2O}}']) {
      test('renders the translated formula: $source', () {
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        _checkBoxParity(
          actual,
          renderToBox(_renderOracle(source)),
          because: source,
        );
        // The literal command spelling would be much wider than the formula.
        check(
          actual.width,
          because: source,
        ).isLessThan(renderToBox('\\text{${escapeLatexText(source)}}').width);
      });
    }

    // A whole-document raw fallback keeps its own grouping, so only the
    // rendered dimensions and glyphs are comparable with the oracle.
    for (final source in <String>[
      r'\ce{H2O}^{{\prime}}',
      r'x + \ce{H2O}^{{\prime}}',
    ]) {
      test('renders the scripted formula: $source', () {
        final document = LatexCodec.decode(source);
        final actual = renderNodesToBox(KatexLowering.lower(document));
        final expected = renderToBox(_renderOracle(source));
        check(actual.width, because: source).isCloseTo(expected.width, 1e-6);
        check(actual.height, because: source).isCloseTo(expected.height, 1e-6);
        check(actual.depth, because: source).isCloseTo(expected.depth, 1e-6);
        check(_glyphs(actual), because: source).deepEquals(_glyphs(expected));
        check(
          actual.width,
          because: source,
        ).isLessThan(renderToBox('\\text{${escapeLatexText(source)}}').width);
      });
    }

    test('text-mode chemistry shows its unmarked body', () {
      const source = r'\text{a \ce{H2O}}';
      final document = LatexCodec.decode(source);
      final actual = renderNodesToBox(KatexLowering.lower(document));
      _checkBoxParity(actual, renderToBox(r'\text{a H2O}'), because: source);
    });
  });

  group('bare charge spellings', () {
    for (final source in <String>[
      r'\ce{H+}',
      r'\ce{OH-}',
      r'\ce{Na+}',
      r'\ce{SO4^2-}',
      r'\ce{Fe^3+}',
      r'\ce{Na+(aq)}',
    ]) {
      test('decodes and renders: $source', () {
        final document = LatexCodec.decode(source);
        check(
          document.root.children.single,
          because: source,
        ).isA<ChemistryNode>();
        _checkBoxParity(
          renderNodesToBox(KatexLowering.lower(document)),
          renderToBox(_renderOracle(source)),
          because: source,
        );
      });
    }

    test('a bare sign never eats a separator or a bond', () {
      for (final source in <String>[
        r'\ce{H2 + O2}',
        r'\ce{C-C}',
        r'\ce{H-(OH)2}',
        r'\ce{H-(OH)2(g)}',
        r'\ce{CH3-(CH2)2-CH3}',
        r'\ce{C-(CH3)3}',
        r'\ce{Ca-(OH)2(aq)}',
        r'\ce{2H2 + O2 -> 2H2O}',
      ]) {
        final document = LatexCodec.decode(source);
        check(
          document.root.children.single,
          because: source,
        ).isA<ChemistryNode>();
        _checkBoxParity(
          renderNodesToBox(KatexLowering.lower(document)),
          renderToBox(_renderOracle(source)),
          because: source,
        );
      }
    });
  });

  group('chemistry atomic layout groups', () {
    test('editing and soft-wrap lowering keep one chemistry group', () {
      final document = MathDocument(
        root: MathSlot([
          ChemistryNode(id: 'chem', latex: r'\ce{2H2 + O2 -> 2H2O}'),
          SymbolNode(id: 'plus', value: '+', kind: SymbolKind.operator),
          SymbolNode(id: 'y', value: 'y', kind: SymbolKind.variable),
        ]),
      );
      final before = document.toLatex();
      final nodes = KatexLowering.lower(
        document,
        forEditing: true,
        softWrap: true,
      );

      check(_markerBoundaries(nodes)).deepEquals(<int>[1, 2]);
      final groups = SoftWrapMarker.rootLayoutGroups(document.root);
      check(groups.length).equals(3);
      check(groups.first.length).equals(1);
      check(groups.first.single).isA<ChemistryNode>();
      final box = renderNodesToBox(nodes);
      check(_sourceIds(box).where((id) => id == 'chem')).length.equals(1);
      check(document.toLatex()).equals(before);
      check(before.contains(SoftWrapMarker.sourceIdPrefix)).isFalse;
      check(before.contains(r'\allowbreak')).isFalse;
    });

    test('chemistry and its script share one soft-wrap group', () {
      final document = LatexCodec.decode(r'\ce{H2O}^2+x');
      final nodes = KatexLowering.lower(document, softWrap: true);

      check(_markerBoundaries(nodes)).deepEquals(<int>[2, 3]);
      check(nodes.first).isA<SupSubParseNode>();
      final chemistry = document.root.children[0];
      check(
        _sourceIds(renderNodesToBox(nodes)).where((id) => id == chemistry.id),
      ).length.equals(1);
      check(document.toLatex()).equals(r'\ce{H2O}^2+x');
    });
  });
}
