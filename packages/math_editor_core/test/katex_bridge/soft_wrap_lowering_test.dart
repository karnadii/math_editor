import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/soft_wrap_marker.dart';
import 'package:test/test.dart';

SymbolNode _symbol(String id, String value, {SymbolKind? kind}) =>
    SymbolNode(id: id, value: value, kind: kind ?? SymbolKind.variable);

ScriptNode _script(String id, String value) => ScriptNode(
  id: id,
  superscript: MathSlot([
    SymbolNode(id: value, value: value, kind: SymbolKind.number),
  ]),
);

List<int> _markerBoundaries(List<ParseNode> nodes) {
  final result = <int>[];
  for (final node in nodes) {
    if (node is! HtmlParseNode) continue;
    final id = node.attributes['id'];
    final boundary = id == null ? null : SoftWrapMarker.parseBoundaryIndex(id);
    if (boundary != null) result.add(boundary);
  }
  return result;
}

List<int> _markerPenalties(List<ParseNode> nodes) {
  final result = <int>[];
  for (final node in nodes) {
    if (node is! HtmlParseNode) continue;
    final id = node.attributes['id'];
    final penalty = id == null ? null : SoftWrapMarker.parsePenalty(id);
    if (penalty != null) result.add(penalty);
  }
  return result;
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

List<String> _glyphs(BoxNode box) {
  final result = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case SpanNode(:final children):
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
      case GlyphNode(:final text):
        result.add(text);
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

List<double> _dimensions(BoxNode box) => <double>[
  box.width,
  box.height,
  box.depth,
];

void _checkParity(MathDocument document, {bool forEditing = false}) {
  final plain = KatexLowering.lower(document, forEditing: forEditing);
  final wrapped = KatexLowering.lower(
    document,
    forEditing: forEditing,
    softWrap: true,
  );
  final plainBox = renderNodesToBox(plain);
  final wrappedBox = renderNodesToBox(wrapped);
  check(_dimensions(wrappedBox)).deepEquals(_dimensions(plainBox));
  check(_glyphs(wrappedBox)).deepEquals(_glyphs(plainBox));
  check(
    _sourceIds(
      wrappedBox,
    ).where((id) => SoftWrapMarker.parseBoundaryIndex(id) == null).toList(),
  ).deepEquals(_sourceIds(plainBox));
}

void main() {
  group('opt-in soft-wrap lowering', () {
    test('default and explicit false emit no editor markers', () {
      final document = mathDocumentFromLatex('x^2+y');
      final defaultNodes = KatexLowering.lower(document);
      final explicitNodes = KatexLowering.lower(document, softWrap: false);
      check(_markerBoundaries(defaultNodes)).isEmpty;
      check(_markerBoundaries(explicitNodes)).isEmpty;
      check(
        _dimensions(renderNodesToBox(defaultNodes)),
      ).deepEquals(_dimensions(renderNodesToBox(explicitNodes)));
    });

    test('emits markers only between root groups, never base/scripts', () {
      final document = MathDocument(
        root: MathSlot([
          _symbol('x', 'x'),
          _script('xScript', '2'),
          RawLatexNode(id: 'raw', latex: 'yz'),
          _script('rawScript', '3'),
          FractionNode(
            id: 'fraction',
            numerator: MathSlot([_symbol('a', 'a'), _symbol('b', 'b')]),
            denominator: MathSlot([_symbol('c', 'c')]),
          ),
        ]),
      );
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([2, 4]);
      _checkParity(document);
    });

    test('leading scripts form one group before the first break', () {
      final document = MathDocument(
        root: MathSlot([
          _script('leadingSup', '2'),
          ScriptNode(
            id: 'leadingSub',
            subscript: MathSlot([_symbol('one', '1', kind: SymbolKind.number)]),
          ),
          _symbol('x', 'x'),
          _script('xScript', '3'),
          _symbol('y', 'y'),
        ]),
      );
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([2, 4]);
      check(nodes.first).isA<SupSubParseNode>();
      _checkParity(document);
    });

    test('a multi-atom raw node remains atomic', () {
      final document = MathDocument(
        root: MathSlot([
          RawLatexNode(id: 'raw', latex: 'xy'),
          _symbol('z', 'z'),
        ]),
      );
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([1]);
      check(nodes.length).equals(4);
      check(nodes[0]).isA<HtmlParseNode>();
      check(nodes[1]).isA<MathOrdParseNode>();
      _checkParity(document);
      final direct = renderToBox(document.toLatex());
      final wrappedBox = renderNodesToBox(nodes);
      check(wrappedBox.width).isCloseTo(direct.width, 1e-6);
      check(wrappedBox.height).isCloseTo(direct.height, 1e-6);
      check(wrappedBox.depth).isCloseTo(direct.depth, 1e-6);
    });

    test('structured nodes and their nested slots never gain markers', () {
      final document = mathDocumentFromLatex(r'\frac{a+b}{c+d}+x');
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([1, 2]);
      final box = renderNodesToBox(nodes);
      check(
        _sourceIds(
          box,
        ).where((id) => SoftWrapMarker.parseBoundaryIndex(id) != null).length,
      ).equals(2);
      _checkParity(document);
    });

    test('markers carry the break penalty between adjacent root groups', () {
      final document = MathDocument(
        root: MathSlot([
          _symbol('a', 'a'),
          _symbol('plus', '+', kind: SymbolKind.operator),
          _symbol('b', 'b'),
          _symbol('eq', '=', kind: SymbolKind.relation),
          _symbol('c', 'c'),
          _symbol('comma', ',', kind: SymbolKind.punctuation),
          _symbol('d', 'd'),
          RawLatexNode(id: 'raw', latex: 'x=y'),
        ]),
      );
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([1, 2, 3, 4, 5, 6, 7]);
      check(_markerPenalties(nodes)).deepEquals([
        SoftWrapMarker.operatorPenalty, // a | +
        SoftWrapMarker.trailingOperatorPenalty, // + | b
        SoftWrapMarker.relationPenalty, // b | =
        SoftWrapMarker.trailingOperatorPenalty, // = | c
        SoftWrapMarker.leadingPunctuationPenalty, // c | ,
        SoftWrapMarker.punctuationPenalty, // , | d
        SoftWrapMarker.ordinaryPenalty, // d | raw
      ]);
      _checkParity(document);
    });

    test('user raw allowbreak is not an editor marker', () {
      final document = MathDocument(
        root: MathSlot([
          _symbol('a', 'a'),
          RawLatexNode(id: 'raw', latex: r'\allowbreak'),
          _symbol('b', 'b'),
        ]),
      );
      final before = document.toLatex();
      final nodes = KatexLowering.lower(document, softWrap: true);
      check(_markerBoundaries(nodes)).deepEquals([1, 2]);
      final ids = _sourceIds(renderNodesToBox(nodes));
      check(ids.where((id) => id == 'raw').length).equals(1);
      check(SoftWrapMarker.parseBoundaryIndex('raw')).isNull;
      check(document.toLatex()).equals(before);
      _checkParity(document);
    });

    test('empty and single-group roots have no marker', () {
      check(
        _markerBoundaries(
          KatexLowering.lower(const MathDocument(), softWrap: true),
        ),
      ).isEmpty;
      final document = MathDocument(
        root: MathSlot([_symbol('x', 'x'), _script('script', '2')]),
      );
      check(
        _markerBoundaries(KatexLowering.lower(document, softWrap: true)),
      ).isEmpty;
    });

    test('trailing binary editing spacing and its source ref survive', () {
      final document = mathDocumentFromLatex(r'x^2+');
      final nodes = KatexLowering.lower(
        document,
        forEditing: true,
        softWrap: true,
      );
      check(_markerBoundaries(nodes)).deepEquals([2]);
      check(nodes.last).isA<HtmlParseNode>();
      check(
        (nodes.last as HtmlParseNode).attributes['id'],
      ).equals(document.root.children.last.id);
      _checkParity(document, forEditing: true);
    });

    test('AST and public LaTeX are unchanged and marker-free', () {
      final document = mathDocumentFromLatex(r'x^2+\frac{a}{b}+y');
      final before = document.toLatex();
      final decodedBefore = LatexCodec.decode(before);
      KatexLowering.lower(document, softWrap: true);
      check(document.toLatex()).equals(before);
      check(before.contains(SoftWrapMarker.sourceId(0))).isFalse;
      check(before.contains(r'\allowbreak')).isFalse;
      final decodedAfter = LatexCodec.decode(document.toLatex());
      check(decodedAfter.equalsIgnoringIds(decodedBefore)).isTrue;
    });
  });

  group('wrapped dimension and glyph parity', () {
    for (final source in <String>[
      'a+b',
      r'x^2+y_1',
      r'\frac{a+b}{c}+d',
      r'\sqrt{x+y}',
      r'\left(\frac{a}{b}\right)',
      r'\sum_{i=1}^n',
      r'\text{hello world}+x',
      r'\begin{pmatrix}a&b\\c&d\end{pmatrix}+x',
    ]) {
      test('wrapped $source matches direct KaTeX dimensions', () {
        final document = mathDocumentFromLatex(source);
        final wrapped = renderNodesToBox(
          KatexLowering.lower(document, softWrap: true),
        );
        final direct = renderToBox(document.toLatex());
        check(wrapped.width).isCloseTo(direct.width, 1e-6);
        check(wrapped.height).isCloseTo(direct.height, 1e-6);
        check(wrapped.depth).isCloseTo(direct.depth, 1e-6);
        _checkParity(document);
      });
    }

    test('explicit raw line breaks retain their VListNode and parity', () {
      final document = MathDocument(
        root: MathSlot([
          RawLatexNode(id: 'lines', latex: r'a\\b'),
          _symbol('c', 'c'),
        ]),
      );
      final wrapped = renderNodesToBox(
        KatexLowering.lower(document, softWrap: true),
      );
      check(wrapped).isA<SpanNode>();
      check((wrapped as SpanNode).children.single).isA<VListNode>();
      _checkParity(document);
    });
  });
}
