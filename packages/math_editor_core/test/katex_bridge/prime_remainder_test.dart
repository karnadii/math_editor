import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:test/test.dart';

const _cases =
    <
      ({
        String source,
        String canonical,
        int primes,
        List<String> remainder,
        String base,
        bool subscript,
      })
    >[
      (
        source: r'x^{\prime\alpha}',
        canonical: r'x^{\prime\alpha}',
        primes: 1,
        remainder: ['SymbolNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime{2}}',
        canonical: r'x^{\prime2}',
        primes: 1,
        remainder: ['SymbolNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime\frac{1}{2}}',
        canonical: r'x^{\prime\frac{1}{2}}',
        primes: 1,
        remainder: ['FractionNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime x_i}',
        canonical: r'x^{\prime x_i}',
        primes: 1,
        remainder: ['SymbolNode', 'ScriptNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime\text{hi}}',
        canonical: r'x^{\prime\text{hi}}',
        primes: 1,
        remainder: ['TextNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime\sqrt{2}}',
        canonical: r'x^{\prime\sqrt{2}}',
        primes: 1,
        remainder: ['RadicalNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x^{\prime\prime{{2}}}',
        canonical: r'x^{\prime\prime2}',
        primes: 2,
        remainder: ['SymbolNode'],
        base: 'SymbolNode',
        subscript: false,
      ),
      (
        source: r'x_i^{\prime\alpha}',
        canonical: r'x^{\prime\alpha}_i',
        primes: 1,
        remainder: ['SymbolNode'],
        base: 'SymbolNode',
        subscript: true,
      ),
      (
        source: r'\ce{H2O}^{\prime\alpha}',
        canonical: r'\ce{H2O}^{\prime\alpha}',
        primes: 1,
        remainder: ['SymbolNode'],
        base: 'ChemistryNode',
        subscript: false,
      ),
      (
        source: r'\ce{H2O}^{\prime{2}}',
        canonical: r'\ce{H2O}^{\prime2}',
        primes: 1,
        remainder: ['SymbolNode'],
        base: 'ChemistryNode',
        subscript: false,
      ),
      (
        source: r'\ce{H2O}^{\prime\frac{1}{2}}',
        canonical: r'\ce{H2O}^{\prime\frac{1}{2}}',
        primes: 1,
        remainder: ['FractionNode'],
        base: 'ChemistryNode',
        subscript: false,
      ),
      (
        source: r'\ce{H2O}_i^{\prime\frac{1}{2}}',
        canonical: r'\ce{H2O}^{\prime\frac{1}{2}}_i',
        primes: 1,
        remainder: ['FractionNode'],
        base: 'ChemistryNode',
        subscript: true,
      ),
    ];

List<MathNode> _flatten(MathSlot slot) => <MathNode>[
  for (final child in slot.children) ...<MathNode>[
    child,
    ..._flattenSlots(child.slots),
  ],
];

List<MathNode> _flattenSlots(List<MathSlot> slots) => <MathNode>[
  for (final slot in slots) ..._flatten(slot),
];

List<String> _types(List<MathNode> nodes) =>
    nodes.map((node) => node.runtimeType.toString()).toList();

void _checkStructured(
  MathDocument document,
  String source,
  String canonical,
  int primes,
  List<String> remainder,
  String base,
  bool subscript,
) {
  check(
    _types(document.root.children),
    because: source,
  ).deepEquals(<String>[base, 'ScriptNode']);
  check(
    _flatten(document.root).whereType<RawLatexNode>(),
    because: source,
  ).isEmpty;
  final script = document.root.children.last as ScriptNode;
  check(script.explicitPrimeGroup, because: source).isTrue;
  check(script.superscript, because: source).isNotNull;
  final superscript = script.superscript!;
  check(
    superscript.children.length,
    because: source,
  ).equals(primes + remainder.length);
  for (var i = 0; i < primes; i++) {
    check(
      (superscript.children[i] as SymbolNode).value,
      because: source,
    ).equals(r'\prime');
  }
  check(
    _types(superscript.children.skip(primes).toList()),
    because: source,
  ).deepEquals(remainder);
  check(script.subscript != null, because: source).equals(subscript);
  check(LatexCodec.encode(document), because: source).equals(canonical);

  final redecoded = LatexCodec.decode(canonical);
  check(document.equalsIgnoringIds(redecoded), because: source).isTrue;
  check(LatexCodec.encode(redecoded), because: source).equals(canonical);
}

String _boxSignature(BoxNode box) {
  final output = StringBuffer();
  void visit(BoxNode node, int depth) {
    if (depth > 24) return;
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

String _chemistryOracle(String source) {
  final prepared = ChemistryPreprocessor.prepare(source);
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

BoxNode _loweredBox(String source) =>
    renderNodesToBox(KatexLowering.lower(LatexCodec.decode(source)));

void main() {
  group('leading-prime remainder AST', () {
    for (final entry in _cases) {
      test('structured and idempotent: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        _checkStructured(
          document,
          entry.source,
          entry.canonical,
          entry.primes,
          entry.remainder,
          entry.base,
          entry.subscript,
        );
      });
    }

    for (final entry in <(String, String)>[
      (r"x'^{2}", r"x'^2"),
      (r"x'^{\alpha}", r"x'^{\alpha}"),
      (r"x'^{x_i}", r"x'^{x_i}"),
      (r"\ce{H2O}'^{2}", r"\ce{H2O}'^2"),
      (r"\ce{H2O}'^{\frac{1}{2}}", r"\ce{H2O}'^{\frac{1}{2}}"),
    ]) {
      test('transparent braced remainder: ${entry.$1}', () {
        final document = LatexCodec.decode(entry.$1);
        check(
          _flatten(document.root).whereType<RawLatexNode>(),
          because: entry.$1,
        ).isEmpty;
        check(document.root.children.last).isA<ScriptNode>();
        check(LatexCodec.encode(document), because: entry.$1).equals(entry.$2);
        check(LatexCodec.decode(entry.$2).equalsIgnoringIds(document)).isTrue;
      });
    }

    test('first, middle and later chemistry commands stay independent', () {
      const source =
          r"\ce{H2O}^{\prime\alpha}+\ce{O2}'^{\beta}"
          r"+\ce{NaCl}^{\prime{2}}";
      const canonical =
          r"\ce{H2O}^{\prime\alpha}+\ce{O2}'^{\beta}"
          r"+\ce{NaCl}^{\prime2}";
      final document = LatexCodec.decode(source);

      check(_types(document.root.children)).deepEquals(<String>[
        'ChemistryNode',
        'ScriptNode',
        'SymbolNode',
        'ChemistryNode',
        'ScriptNode',
        'SymbolNode',
        'ChemistryNode',
        'ScriptNode',
      ]);
      check(_flatten(document.root).whereType<RawLatexNode>()).isEmpty;
      check(LatexCodec.encode(document)).equals(canonical);
      check(LatexCodec.decode(canonical).equalsIgnoringIds(document)).isTrue;
    });

    for (final source in <String>[
      r"x'",
      r"x''",
      r"x'''",
      r"x'^2",
      r"x''^2",
      r"\ce{H2O}'",
      r"\ce{H2O}'^2",
      r"\ce{H2O}''^2",
    ]) {
      test('earlier prime spellings remain stable: $source', () {
        final document = LatexCodec.decode(source);
        check(_flatten(document.root).whereType<RawLatexNode>()).isEmpty;
        check(document.root.children.last).isA<ScriptNode>();
        check(LatexCodec.encode(document)).equals(source);
        check(LatexCodec.decode(source).equalsIgnoringIds(document)).isTrue;
      });
    }
  });

  group('leading-prime remainder box parity', () {
    for (final entry in _cases) {
      test('exact lowered box parity: ${entry.source}', () {
        final actual = _loweredBox(entry.source);
        final canonical = _loweredBox(entry.canonical);
        final expected = renderToBox(
          entry.base == 'ChemistryNode'
              ? _chemistryOracle(entry.source)
              : entry.source,
        );

        _checkBoxParity(actual, expected, because: entry.source);
        _checkBoxParity(canonical, expected, because: entry.canonical);
      });
    }

    test('first, middle and later chemistry boxes match the oracle', () {
      const source =
          r"\ce{H2O}^{\prime\alpha}+\ce{O2}'^{\beta}"
          r"+\ce{NaCl}^{\prime{2}}";
      const canonical =
          r"\ce{H2O}^{\prime\alpha}+\ce{O2}'^{\beta}"
          r"+\ce{NaCl}^{\prime2}";
      final expected = renderToBox(_chemistryOracle(source));

      _checkBoxParity(_loweredBox(source), expected, because: source);
      _checkBoxParity(_loweredBox(canonical), expected, because: canonical);
    });
  });
}
