import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:test/test.dart';

const _bracedBaseCases = <({String source, String canonical})>[
  (source: r'{x}_i^{\prime\alpha}', canonical: r'{x}^{\prime\alpha}_i'),
  (source: r'{x}^{\prime\alpha}_i', canonical: r'{x}^{\prime\alpha}_i'),
  (source: r'{x} ^{\prime\alpha}', canonical: r'{x}^{\prime\alpha}'),
  (
    source: r'\frac{{x}_i^{\prime\alpha}}{z}',
    canonical: r'\frac{{x}^{\prime\alpha}_i}{z}',
  ),
  (source: r"{x}'^{\alpha}_i", canonical: r"{x}'^{\alpha}_i"),
  (source: r"{x} '^{\alpha}", canonical: r"{x}'^{\alpha}"),
  (
    source: r"\frac{{x}'^{\alpha}_i}{z}",
    canonical: r"\frac{{x}'^{\alpha}_i}{z}",
  ),
];

const _subscriptPrimeCases = <({String source, String canonical})>[
  (source: r"x_i'", canonical: r"x'_i"),
  (source: r"x_i'^2", canonical: r"x'^2_i"),
  (source: r"x_i'^{\alpha}", canonical: r"x'^{\alpha}_i"),
  (source: r"\ce{H2O}_i'", canonical: r"\ce{H2O}'_i"),
  (source: r"\ce{H2O}_i'^2", canonical: r"\ce{H2O}'^2_i"),
  (source: r"\ce{2H2 + O2 -> 2H2O}_i'", canonical: r"\ce{2H2 + O2 -> 2H2O}'_i"),
  (
    source: r"\ce{2H2 + O2 -> 2H2O}_i'^2",
    canonical: r"\ce{2H2 + O2 -> 2H2O}'^2_i",
  ),
];

const _geometryRemainders = <String>[
  r'\sin x',
  r'\sum_{i=1}^n',
  r'\left(x_i\right)',
  r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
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
          : '\\text{${chemistry.latex}}',
    );
    cursor = entry.key + chemistry.latex.length;
  }
  output.write(source.substring(cursor));
  return output.toString();
}

BoxNode _loweredBox(String source) =>
    renderNodesToBox(KatexLowering.lower(LatexCodec.decode(source)));

void _checkIdempotent(String source, String canonical) {
  final document = LatexCodec.decode(source);
  check(LatexCodec.encode(document), because: source).equals(canonical);
  final redecoded = LatexCodec.decode(canonical);
  check(document.equalsIgnoringIds(redecoded), because: source).isTrue;
  check(LatexCodec.encode(redecoded), because: source).equals(canonical);
}

void main() {
  group('braced-base boundaries', () {
    for (final entry in _bracedBaseCases) {
      test('structured boundary and idempotence: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        _checkIdempotent(entry.source, entry.canonical);

        final numerator = entry.source.startsWith(r'\frac')
            ? (document.root.children.single as FractionNode).numerator
            : document.root;
        check(
          _types(numerator.children),
          because: entry.source,
        ).deepEquals(<String>['RawLatexNode', 'ScriptNode']);
        check(
          (numerator.children.first as RawLatexNode).latex,
          because: entry.source,
        ).equals('{x}');
        final script = numerator.children.last as ScriptNode;
        check(
          script.explicitPrimeGroup,
          because: entry.source,
        ).equals(entry.source.contains(r'^{\prime'));
        check(script.superscript, because: entry.source).isNotNull;
        check(
          script.subscript != null,
          because: entry.source,
        ).equals(entry.source.contains('_i'));
        check(
          _flatten(script.superscript!).whereType<RawLatexNode>(),
          because: entry.source,
        ).isEmpty;
      });
    }

    for (final entry in _bracedBaseCases) {
      test('exact source and canonical box parity: ${entry.source}', () {
        final expected = renderToBox(entry.source);
        _checkBoxParity(
          _loweredBox(entry.source),
          expected,
          because: entry.source,
        );
        _checkBoxParity(
          _loweredBox(entry.canonical),
          expected,
          because: entry.canonical,
        );
      });
    }
  });

  group('subscript-before-prime normalization', () {
    for (final entry in _subscriptPrimeCases) {
      test('AST and idempotence: ${entry.source}', () {
        final document = LatexCodec.decode(entry.source);
        _checkIdempotent(entry.source, entry.canonical);
        final script = document.root.children.last as ScriptNode;
        check(script.explicitPrimeGroup, because: entry.source).isFalse;
        check(script.subscript, because: entry.source).isNotNull;
        check(script.superscript, because: entry.source).isNotNull;
        check(
          _flatten(document.root).whereType<RawLatexNode>(),
          because: entry.source,
        ).isEmpty;
      });

      test('exact source and canonical box parity: ${entry.source}', () {
        final expected = renderToBox(
          entry.source.contains(r'\ce')
              ? _chemistryOracle(entry.source)
              : entry.source,
        );
        _checkBoxParity(
          _loweredBox(entry.source),
          expected,
          because: entry.source,
        );
        _checkBoxParity(
          _loweredBox(entry.canonical),
          expected,
          because: entry.canonical,
        );
      });
    }
  });

  group('geometry-sensitive mixed primes', () {
    for (final remainder in _geometryRemainders) {
      final explicit = 'x^{\\prime$remainder}';
      final shorthand = "x'^{$remainder}";
      test('explicit and shorthand stay structured: $remainder', () {
        for (final source in <String>[explicit, shorthand]) {
          final document = LatexCodec.decode(source);
          check(
            _types(document.root.children),
            because: source,
          ).deepEquals(<String>['SymbolNode', 'ScriptNode']);
          final script = document.root.children.last as ScriptNode;
          check(
            script.explicitPrimeGroup,
            because: source,
          ).equals(source == explicit);
          check(
            _flatten(document.root).whereType<RawLatexNode>(),
            because: source,
          ).isEmpty;
          check(LatexCodec.encode(document), because: source).equals(source);
          check(LatexCodec.decode(source).equalsIgnoringIds(document)).isTrue;
        }
      });

      test('explicit source and canonical box parity: $remainder', () {
        final expected = renderToBox(explicit);
        _checkBoxParity(_loweredBox(explicit), expected, because: explicit);
      });

      test('shorthand source and canonical box parity: $remainder', () {
        final expected = renderToBox(shorthand);
        _checkBoxParity(_loweredBox(shorthand), expected, because: shorthand);
      });
    }

    for (final entry in <(String, String)>[
      (r"x'", r"x'"),
      (r"x''", r"x''"),
      (r"x'''", r"x'''"),
      (r"x'^2", r"x'^2"),
      (r"x''^2", r"x''^2"),
      (r"x'^{\alpha}", r"x'^{\alpha}"),
      (r"x^{\prime\alpha}", r"x^{\prime\alpha}"),
      (r"x^{\prime{2}}", r"x^{\prime2}"),
      (r"x'^{2}", r"x'^2"),
      (r"x^{\prime\frac{1}{2}}", r"x^{\prime\frac{1}{2}}"),
      (r"x'^{\frac{1}{2}}", r"x'^{\frac{1}{2}}"),
      (r"\ce{H2O}'^2", r"\ce{H2O}'^2"),
      (r"\ce{H2O}''^2", r"\ce{H2O}''^2"),
      (r"\ce{H2O}'^{\alpha}", r"\ce{H2O}'^{\alpha}"),
      (r"\ce{H2O}^{\prime\alpha}", r"\ce{H2O}^{\prime\alpha}"),
    ]) {
      test('round 1-6 prime corpus remains stable: ${entry.$1}', () {
        final document = LatexCodec.decode(entry.$1);
        check(
          _flatten(document.root).whereType<RawLatexNode>(),
          because: entry.$1,
        ).isEmpty;
        _checkIdempotent(entry.$1, entry.$2);
      });
    }
  });
}
