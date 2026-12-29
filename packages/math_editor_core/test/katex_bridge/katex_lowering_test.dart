import 'dart:io';

import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

/// Returns the source ids carried on every `SpanNode` in [box], in render
/// order. Each tagged atom/slot contributes exactly one entry.
List<String> sourceIdsIn(BoxNode box) {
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

/// The set of `SourceRef`s that [document] contributes: one per atom and one
/// per empty slot (plus the root when the root slot is empty).
Set<String> expectedSourceIds(MathDocument document) {
  final refs = <String>{};

  late final void Function(MathSlot, String?, int?) visitSlot;
  late final void Function(MathNode) visitNode;

  visitSlot = (slot, ownerId, slotIndex) {
    if (slot.isEmpty) {
      refs.add(
        ownerId == null
            ? SourceRef.root.format()
            : SourceRef.slot(ownerId, slotIndex!).format(),
      );
      return;
    }
    for (final child in slot.children) {
      visitNode(child);
    }
  };

  visitNode = (node) {
    final isAtom =
        node is SymbolNode || node is RawLatexNode || node is FunctionNode;
    if (isAtom) refs.add(SourceRef.atom(node.id).format());
    final slots = node.slots;
    for (var i = 0; i < slots.length; i++) {
      visitSlot(slots[i], node.id, i);
    }
  };

  visitSlot(document.root, null, null);
  return refs;
}

/// Asserts that [box] carries exactly [expected] source ids, once each.
void checkSourceIds(BoxNode box, Set<String> expected) {
  final ids = sourceIdsIn(box);
  check(
    ids.toSet(),
    because: 'source ids present in the box tree',
  ).deepEquals(expected);
  check(
    ids.length,
    because: 'no source id appears more than once',
  ).equals(expected.length);
}

/// Asserts that lowering [document] renders with the same root dimensions as
/// KaTeX's own parse of [source].
void checkSameDimensions(MathDocument document, String source) {
  final actual = renderNodesToBox(KatexLowering.lower(document));
  const options = KatexOptions(preserveInlineTags: true);
  final expected = renderToBox(source, options: options);
  check(actual.width).isCloseTo(expected.width, 1e-6);
  check(actual.height).isCloseTo(expected.height, 1e-6);
  check(actual.depth).isCloseTo(expected.depth, 1e-6);
}

List<String> loadCorpus() {
  final file = File('test/fixtures/latex_corpus.txt');
  check(file.existsSync(), because: 'latex corpus fixture exists').isTrue;
  return file
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
}

void main() {
  final corpus = loadCorpus();

  group('corpus lowering', () {
    test('fixture has 202 expressions', () {
      check(corpus.length).equals(202);
    });

    for (final line in corpus) {
      test('lower($line) matches renderToBox and tags every atom', () {
        final document = mathDocumentFromLatex(line);
        final canonical = document.toLatex();
        checkSameDimensions(document, canonical);
        final boxes = renderNodesToBox(KatexLowering.lower(document));
        checkSourceIds(boxes, expectedSourceIds(document));
      });
    }
  });

  group('specific lowering cases', () {
    test('an empty numerator and denominator each get a slot id', () {
      final fraction = FractionNode(
        id: 'n1',
        numerator: MathSlot.empty,
        denominator: MathSlot.empty,
      );
      final doc = MathDocument(root: MathSlot([fraction]));
      final nodes = KatexLowering.lower(doc);
      check(nodes.length).equals(1);
      final boxes = renderNodesToBox(nodes);
      checkSourceIds(boxes, {
        SourceRef.slot('n1', 0).format(),
        SourceRef.slot('n1', 1).format(),
      });
    });

    test('an empty root slot uses SourceRef.root', () {
      final boxes = renderNodesToBox(KatexLowering.lower(const MathDocument()));
      checkSourceIds(boxes, {SourceRef.root.format()});
    });

    test('a leading ScriptNode gets an empty base', () {
      final script = ScriptNode(
        id: 'n2',
        superscript: MathSlot([
          SymbolNode(id: 'n3', value: '2', kind: SymbolKind.number),
        ]),
      );
      final doc = MathDocument(root: MathSlot([script]));
      final nodes = KatexLowering.lower(doc);
      check(nodes.length).equals(1);
      check(nodes.single).isA<SupSubParseNode>();
      final boxes = renderNodesToBox(nodes);
      checkSourceIds(boxes, {SourceRef.atom('n3').format()});
    });

    test('a BigOpNode with limits lowers to OpNode plus SupSubNode', () {
      final doc = mathDocumentFromLatex(r'\sum_{i=1}^n');
      final nodes = KatexLowering.lower(doc);
      check(nodes.single).isA<SupSubParseNode>();
      final supsub = nodes.single as SupSubParseNode;
      check(supsub.base).isA<OpParseNode>();
      check((supsub.base! as OpParseNode).name).equals(r'\sum');
      checkSameDimensions(doc, doc.toLatex());
      checkSourceIds(renderNodesToBox(nodes), expectedSourceIds(doc));
    });

    test(r'\left(...\right) lowers to a LeftRightNode', () {
      final doc = mathDocumentFromLatex(r'\left(\frac{a}{b}\right)');
      final nodes = KatexLowering.lower(doc);
      check(nodes.single).isA<LeftRightParseNode>();
      final leftright = nodes.single as LeftRightParseNode;
      check(leftright.left).equals('(');
      check(leftright.right).equals(')');
      checkSameDimensions(doc, doc.toLatex());
      checkSourceIds(renderNodesToBox(nodes), expectedSourceIds(doc));
    });

    test('text characters are tagged individually', () {
      final doc = mathDocumentFromLatex(r'\text{hi}');
      final boxes = renderNodesToBox(KatexLowering.lower(doc));
      checkSourceIds(boxes, expectedSourceIds(doc));
      check(expectedSourceIds(doc).length).equals(2);
    });

    test('a delimited matrix lowers to an ArrayNode with tagged cells', () {
      final doc = mathDocumentFromLatex(
        r'\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      );
      final nodes = KatexLowering.lower(doc);
      check(nodes.single).isA<LeftRightParseNode>();
      final array = (nodes.single as LeftRightParseNode).body.single;
      check(array).isA<ArrayParseNode>();
      check((array as ArrayParseNode).body.length).equals(2);
      checkSameDimensions(doc, doc.toLatex());
      checkSourceIds(renderNodesToBox(nodes), expectedSourceIds(doc));
    });

    test('aligned lowers to a bare ArrayNode with tagged cells', () {
      final doc = mathDocumentFromLatex(
        r'\begin{aligned}a&=b\\c&=d\end{aligned}',
      );
      final nodes = KatexLowering.lower(doc);
      check(nodes.single).isA<ArrayParseNode>();
      checkSameDimensions(doc, doc.toLatex());
      checkSourceIds(renderNodesToBox(nodes), expectedSourceIds(doc));
    });

    test('a raw LaTeX atom is tagged exactly once', () {
      final doc = mathDocumentFromLatex(r'\mathbf{x}');
      final boxes = renderNodesToBox(KatexLowering.lower(doc));
      checkSourceIds(boxes, expectedSourceIds(doc));
      check(expectedSourceIds(doc).length).equals(1);
    });

    test('a multi-atom raw atom tags one representative inner leaf', () {
      final doc = MathDocument(
        root: MathSlot([RawLatexNode(id: 'raw', latex: 'xy')]),
      );
      final nodes = KatexLowering.lower(doc);
      final boxes = renderNodesToBox(nodes);

      checkSourceIds(boxes, expectedSourceIds(doc));
      check(
        nodes.length,
        because: 'raw atoms stay spliced, not grouped',
      ).equals(2);
      check(nodes.first).isA<HtmlParseNode>();
      check((nodes.first as HtmlParseNode).body.length).equals(1);
      checkSameDimensions(doc, 'xy');
    });

    test('representative raw leaf tags keep dimensions in nested slots', () {
      const source = r'\mathbb{R}\gdef\t{1}\left(y\right)';
      final raw = RawLatexNode(id: 'raw', latex: source);
      final fraction = FractionNode(
        id: 'fraction',
        numerator: MathSlot([raw]),
        denominator: MathSlot([
          SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
        ]),
      );
      final nested = MathDocument(root: MathSlot([fraction]));
      checkSameDimensions(nested, '\\frac{$source}{b}');
      checkSourceIds(
        renderNodesToBox(KatexLowering.lower(nested)),
        expectedSourceIds(nested),
      );

      final adjacent = MathDocument(
        root: MathSlot([
          RawLatexNode(id: 'first', latex: 'xy'),
          RawLatexNode(id: 'second', latex: source),
        ]),
      );
      checkSameDimensions(adjacent, 'xy$source');
      checkSourceIds(
        renderNodesToBox(KatexLowering.lower(adjacent)),
        expectedSourceIds(adjacent),
      );
    });
  });
}
