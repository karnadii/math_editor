import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:test/test.dart';

/// Round 8 regressions: grouped prime remainders and shorthand+explicit mixes
/// must stay structured, and unsupported chemistry containing a newline must
/// still lower to literal text.

const _explicitRemainders = <String>[
  r'\sqrt{2}^{\prime{\alpha\beta}}',
  r'x^{\prime{\alpha\beta}}',
  r'x_i^{\prime{\alpha\beta}}',
  r'\frac{a}{b}^{\prime{\alpha\beta}}',
  r'\left(x\right)^{\prime{\alpha\beta}}',
  r'\hat{x}^{\prime{a b}}',
];

const _shorthandExplicitSymbolBases = <String>[
  r"x'^{\prime\alpha}",
  r"x'^{\prime x}",
  r"x'^{\prime{\alpha\beta}}",
];

const _shorthandExplicitRawBases = <String>[
  r"{x}'^{\prime\alpha}",
  r"{\sin x}'^{\prime\alpha}",
  r"{xy}'^{\prime x}",
  r"{ab}''^{\prime x}",
];

const _primeLeadingRemainders = <({String source, String baseType})>[
  (source: r'x^{\prime{\prime x}}', baseType: 'SymbolNode'),
  (source: r'\sqrt{2}^{\prime{\prime x}}', baseType: 'RadicalNode'),
  (source: r'\hat{x}^{\prime{\prime x}}', baseType: 'RawLatexNode'),
  (source: r'\left(x\right)^{\prime{\prime x}}', baseType: 'DelimiterNode'),
  (source: r'\ce{H2O}^{\prime{\prime x}}', baseType: 'ChemistryNode'),
  (source: r'x^{\prime{\prime y}z}', baseType: 'SymbolNode'),
  (source: r'x^{\prime{\prime\prime x}}', baseType: 'SymbolNode'),
];

const _macroNodeRemainders = <({String source, List<String> types})>[
  (
    source: r'{\sin x}^{\prime{\sin x}}_j',
    types: <String>['RawLatexNode', 'ScriptNode'],
  ),
  (
    source: r'{\sin x}^{\prime{\,}}',
    types: <String>['RawLatexNode', 'ScriptNode'],
  ),
  (source: r'z^{\prime{\,}}', types: <String>['SymbolNode', 'ScriptNode']),
  (
    source: r'x^{\prime{\mathrm{ab}}}',
    types: <String>['SymbolNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{H2O}^{\prime{\sin x}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{H2O}^{\prime{\mathrm{ab}}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{H2O}^{\prime{\,}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{2H2 + O2 -> 2H2O}^{\prime{\hat{x}}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{H2O}^{\prime{\mathbf{v}}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
];

const _unbracedMacroRemainders = <({String source, List<String> types})>[
  (source: r'z^{\prime\,}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\prime\,}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\quad}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\;}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\!}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\:}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime{}}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r"z'^{\prime\,}", types: <String>['SymbolNode', 'ScriptNode']),
  (
    source: r'\frac{a}{b}^{\prime\,}',
    types: <String>['FractionNode', 'ScriptNode'],
  ),
  (
    source: r'\sqrt{2}^{\prime\,}',
    types: <String>['RadicalNode', 'ScriptNode'],
  ),
  (
    source: r'\hat{x}^{\prime\,}',
    types: <String>['RawLatexNode', 'ScriptNode'],
  ),
  (
    source: r'\int_0^1 f^{\prime\,}',
    types: <String>['BigOpNode', 'SymbolNode', 'ScriptNode'],
  ),
  (source: r'\lim_{x\to0}^{\prime\,}', types: <String>['BigOpNode']),
  (
    source: r'\ce{H2O}^{\prime\,}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
];

const _bracedRemainderGroups = <({String source, List<String> types})>[
  (source: r'z^{\prime\,{x}}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\,{xy}}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\,{}}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r'z^{\prime\,{x}y}', types: <String>['SymbolNode', 'ScriptNode']),
  (source: r"z'^{\prime\,{x}}", types: <String>['SymbolNode', 'ScriptNode']),
  (
    source: r'\left(x\right)^{\prime\,{\,}}',
    types: <String>['DelimiterNode', 'ScriptNode'],
  ),
  (
    source: r'\bar{x}^{\prime\,{\,}}',
    types: <String>['RawLatexNode', 'ScriptNode'],
  ),
  (
    source: r'\frac{a}{b}^{\prime\,{}}',
    types: <String>['FractionNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{H2O}^{\prime\,{x}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
  (
    source: r'\ce{2H2 + O2 -> 2H2O}^{\prime\,{x}}',
    types: <String>['ChemistryNode', 'ScriptNode'],
  ),
];

const _shorthandPrimeLeadingRemainders =
    <({String source, List<String> types})>[
      (
        source: r"x'^{\prime{\prime x}}",
        types: <String>['SymbolNode', 'ScriptNode'],
      ),
      (
        source: r"\ce{H2O}'^{\prime{\prime x}}",
        types: <String>['ChemistryNode', 'ScriptNode'],
      ),
      (
        source: r"\ce{2H2 + O2 -> 2H2O}'^{\prime{\prime x}}",
        types: <String>['ChemistryNode', 'ScriptNode'],
      ),
      (
        source: r"{ab}'^{\prime{\prime x}}z",
        types: <String>['RawLatexNode', 'ScriptNode', 'SymbolNode'],
      ),
      (
        source: r"{\sin x}'^{\prime x}_i",
        types: <String>['RawLatexNode', 'ScriptNode'],
      ),
      (
        source: r"x'^{\prime{\prime y}z}",
        types: <String>['SymbolNode', 'ScriptNode'],
      ),
      (
        source: r"x'^{\prime{\prime\prime x}}+1",
        types: <String>['SymbolNode', 'ScriptNode', 'SymbolNode', 'SymbolNode'],
      ),
    ];

List<MathNode> _flatten(MathSlot slot) => <MathNode>[
  for (final child in slot.children) ...<MathNode>[
    child,
    ..._flattenSlots(child.slots),
  ],
];

List<MathNode> _flattenSlots(List<MathSlot> slots) => <MathNode>[
  for (final slot in slots)
    for (final child in slot.children) ...<MathNode>[
      child,
      ..._flattenSlots(child.slots),
    ],
];

List<String> _types(List<MathNode> nodes) =>
    nodes.map((node) => node.runtimeType.toString()).toList();

String _boxSignature(BoxNode box) {
  final output = StringBuffer();
  void visit(BoxNode node, int depth, {bool inScriptBox = false}) {
    if (depth > 24) return;
    // Script/fraction VLists add layout-neutral group wrappers for braced
    // remainders; flatten them so equivalent spellings compare equally.
    if (node is HBoxNode && (inScriptBox || node.children.length == 1)) {
      for (final child in node.children) {
        visit(child, depth, inScriptBox: inScriptBox);
      }
      return;
    }
    if (node is SpanNode && (inScriptBox || node.children.length == 1)) {
      for (final child in node.children) {
        visit(child, depth, inScriptBox: inScriptBox);
      }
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
          visit(child, depth + 1, inScriptBox: inScriptBox);
        }
      case VListNode(:final positions):
        output.write('V');
        for (final position in positions) {
          output.write('@${position.shift.toStringAsFixed(3)}');
          visit(position.box, depth + 1, inScriptBox: true);
        }
      case EncloseNode(:final child):
        output.write('E');
        visit(child, depth + 1, inScriptBox: inScriptBox);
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

BoxNode _loweredBox(String source) =>
    renderNodesToBox(KatexLowering.lower(LatexCodec.decode(source)));

String _oracle(String source) {
  final prepared = ChemistryPreprocessor.prepare(source);
  if (!prepared.hasSources) return source;
  final output = StringBuffer();
  var cursor = 0;
  for (final entry in prepared.sources.entries) {
    if (entry.key < cursor) continue;
    final chemistry = entry.value;
    output.write(source.substring(cursor, entry.key));
    output.write(
      chemistry.supported
          ? '{${ChemistryTranslator.translateBody(chemistry.body)}}'
          : '\\text{${escapeLatexText(chemistry.latex)}}',
    );
    cursor = entry.key + chemistry.latex.length;
  }
  output.write(source.substring(cursor));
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

void _checkStable(String source) {
  final document = LatexCodec.decode(source);
  final canonical = LatexCodec.encode(document);
  final redecoded = LatexCodec.decode(canonical);
  check(
    document.equalsIgnoringIds(redecoded),
    because: '$source canonical $canonical',
  ).isTrue;
  check(
    LatexCodec.encode(redecoded),
    because: '$source canonical $canonical',
  ).equals(canonical);
}

void main() {
  group('grouped prime remainders', () {
    for (final source in _explicitRemainders) {
      test('stays structured and box-exact: $source', () {
        final document = LatexCodec.decode(source);
        final scripts = _flatten(document.root).whereType<ScriptNode>();
        check(scripts, because: source).isNotEmpty;
        for (final script in scripts) {
          check(script.superscript, because: source).isNotNull;
          check(
            script.superscript!.children.whereType<RawLatexNode>(),
            because: source,
          ).isEmpty;
        }
        _checkStable(source);
        final canonical = LatexCodec.encode(document);
        _checkBoxParity(
          _loweredBox(source),
          renderToBox(source),
          because: source,
        );
        _checkBoxParity(
          _loweredBox(canonical),
          renderToBox(source),
          because: canonical,
        );
      });
    }
  });

  group('prime-leading remainders', () {
    for (final entry in _primeLeadingRemainders) {
      test('keeps the script attached: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        check(
          _types(document.root.children),
          because: entry.source,
        ).deepEquals(<String>[entry.baseType, 'ScriptNode']);
        final script = document.root.children.last as ScriptNode;
        check(script.superscript, because: entry.source).isNotNull;
        _checkStable(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          renderToBox(_oracle(entry.source)),
          because: entry.source,
        );
      });
    }
  });

  group('unbraced macro-node remainders', () {
    for (final entry in _unbracedMacroRemainders) {
      test('keeps the script attached: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        check(
          _types(document.root.children),
          because: entry.source,
        ).deepEquals(entry.types);
        final scripts = document.root.children.whereType<ScriptNode>();
        if (entry.types.contains('ScriptNode')) {
          final script = scripts.single;
          check(script.superscript, because: entry.source).isNotNull;
          check(
            script.superscript!.children.whereType<RawLatexNode>().last.latex,
            because: entry.source,
          ).isNotEmpty;
        }
        _checkStable(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          renderToBox(_oracle(entry.source)),
          because: entry.source,
        );
      });
    }
  });

  group('braced remainder groups after a macro token', () {
    for (final entry in _bracedRemainderGroups) {
      test('keeps the script attached: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        check(
          _types(document.root.children),
          because: entry.source,
        ).deepEquals(entry.types);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(script.superscript, because: entry.source).isNotNull;
        check(
          script.superscript!.children.whereType<RawLatexNode>().any(
            (node) => node.latex.startsWith('{'),
          ),
          because: entry.source,
        ).isTrue;
        _checkStable(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          renderToBox(_oracle(entry.source)),
          because: entry.source,
        );
      });
    }
  });

  group('prime subscripts', () {
    for (final source in <String>[
      r'x_{\prime}',
      r'x_{\prime\prime}',
      r'x_{\prime\alpha}',
      r'x^{2}_{\prime}',
    ]) {
      test('keeps the subscript attached: $source', () {
        final document = LatexCodec.decode(source);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(script.subscript, because: source).isNotNull;
        check(
          script.subscript!.children.whereType<SymbolNode>().first.value,
          because: source,
        ).equals(r'\prime');
        _checkStable(source);
        _checkBoxParity(
          _loweredBox(source),
          renderToBox(source),
          because: source,
        );
      });
    }
  });

  group('macro-node prime remainders', () {
    for (final entry in _macroNodeRemainders) {
      test('keeps the script attached: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        check(
          _types(document.root.children),
          because: entry.source,
        ).deepEquals(entry.types);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(script.superscript, because: entry.source).isNotNull;
        _checkStable(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          renderToBox(_oracle(entry.source)),
          because: entry.source,
        );
      });
    }

    test('macro-node remainders keep their braced spelling', () {
      for (final source in <String>[
        r'z^{\prime{\,}}',
        r'x^{\prime{\mathrm{ab}}}',
        r'\ce{H2O}^{\prime{\sin x}}',
      ]) {
        final document = LatexCodec.decode(source);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(
          script.superscript!.children.whereType<RawLatexNode>().single.latex,
          because: source,
        ).startsWith('{');
      }
    });
  });

  group('shorthand prime-leading remainders', () {
    for (final entry in _shorthandPrimeLeadingRemainders) {
      test('keeps the script attached: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        check(
          _types(document.root.children),
          because: entry.source,
        ).deepEquals(entry.types);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(script.explicitPrimeGroup, because: entry.source).isFalse;
        check(script.superscript, because: entry.source).isNotNull;
        check(
          script.superscript!.children.whereType<SymbolNode>().first.value,
          because: entry.source,
        ).equals(r'\prime');
        _checkStable(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          renderToBox(_oracle(entry.source)),
          because: entry.source,
        );
      });
    }

    test('keeps the subscript of a primed braced base', () {
      const source = r"{\sin x}'^{\prime x}_i";
      final document = LatexCodec.decode(source);
      final script = document.root.children.whereType<ScriptNode>().single;
      check(script.subscript, because: source).isNotNull;
      check(
        script.subscript!.children.whereType<SymbolNode>().first.value,
        because: source,
      ).equals('i');
    });

    test('pure shorthand remainders keep their structured atoms', () {
      for (final source in <String>[
        r"x'^{\prime\alpha}",
        r"x'^{\prime x}",
        r"x'^{\prime{\alpha\beta}}",
      ]) {
        final document = LatexCodec.decode(source);
        final script = document.root.children.whereType<ScriptNode>().single;
        check(
          script.superscript!.children.whereType<RawLatexNode>(),
          because: source,
        ).isEmpty;
      }
    });
  });

  group('shorthand plus explicit prime groups', () {
    void checkAttached(String source, String baseType) {
      final document = LatexCodec.decode(source);
      check(
        _types(document.root.children),
        because: source,
      ).deepEquals(<String>[baseType, 'ScriptNode']);
      final script = document.root.children.last as ScriptNode;
      check(script.explicitPrimeGroup, because: source).isFalse;
      check(
        script.superscript!.children.whereType<RawLatexNode>(),
        because: source,
      ).isEmpty;
      _checkStable(source);
      final canonical = LatexCodec.encode(document);
      _checkBoxParity(
        _loweredBox(source),
        renderToBox(source),
        because: source,
      );
      _checkBoxParity(
        _loweredBox(canonical),
        renderToBox(source),
        because: canonical,
      );
    }

    for (final source in _shorthandExplicitSymbolBases) {
      test('keeps the script attached to its symbol base: $source', () {
        checkAttached(source, 'SymbolNode');
      });
    }

    for (final source in _shorthandExplicitRawBases) {
      test('keeps the script attached to its braced base: $source', () {
        checkAttached(source, 'RawLatexNode');
      });
    }
  });

  group('newline literal escaping', () {
    test('escaped newline terminates the control word', () {
      check(escapeLatexText('a\nb')).equals(r'a\newline b');
      check(unescapeLatexText(escapeLatexText('a\nb'))).equals('a\nb');
      check(unescapeLatexText(r'a\newline b')).equals('a\nb');
      check(unescapeLatexText(r'a\newline{}b')).equals('a\nb');
    });

    test('trailing newline text stays structured and canonical', () {
      for (final source in <String>[
        r'\text{\newline}',
        r'\text{a\newline}',
        r'\text{x\newline}',
      ]) {
        final document = LatexCodec.decode(source);
        check(document.root.children.single, because: source).isA<TextNode>();
        check(LatexCodec.encode(document), because: source).equals(source);
      }
      check(escapeLatexText('a\n')).equals(r'a\newline');
      check(unescapeLatexText(escapeLatexText('a\n'))).equals('a\n');
    });

    test('legacy newline text decodes structured', () {
      final document = LatexCodec.decode(r'\text{\newline x}');
      final text = document.root.children.single as TextNode;
      check(
        text.body.children.map((node) => (node as SymbolNode).value).toList(),
      ).deepEquals(<String>['\n', 'x']);
      check(LatexCodec.encode(document)).equals(r'\text{\newline x}');
      check(renderToBox(r'\text{\newline x}').height).isGreaterThan(0);
    });

    for (final source in <String>[
      '\\ce{\nH2O(solid)}',
      '\\ce{%c\nH2O}',
      '\\ce{H2O\n(solid)}',
    ]) {
      test('unsupported multiline chemistry lowers: $source', () {
        final document = LatexCodec.decode(source);
        check(
          document.root.children.whereType<RawLatexNode>(),
          because: source,
        ).isNotEmpty;
        final box = renderNodesToBox(KatexLowering.lower(document));
        check(box.width, because: source).isGreaterThan(0);
        check(box.height, because: source).isGreaterThan(0);
      });
    }
  });

  group('chemistry script oracle still matches', () {
    test(r'\ce{H2O}^{\prime{\alpha\beta}} stays structured', () {
      const source = r'\ce{H2O}^{\prime{\alpha\beta}}';
      final document = LatexCodec.decode(source);
      check(
        _types(document.root.children),
        because: source,
      ).deepEquals(<String>['ChemistryNode', 'ScriptNode']);
      final script = document.root.children.last as ScriptNode;
      check(
        script.superscript!.children.whereType<RawLatexNode>(),
        because: source,
      ).isEmpty;
      final prepared = ChemistryPreprocessor.prepare(source);
      final chemistry = prepared.sources.values.single;
      final expected = renderToBox(
        '{${ChemistryTranslator.translateBody(chemistry.body)}}'
        r'^{\prime{\alpha\beta}}',
      );
      _checkBoxParity(_loweredBox(source), expected, because: source);
    });
  });
}
