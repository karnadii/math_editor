import 'package:checks/checks.dart';
import 'package:flutter_math_editor/editor_internals.dart'
    show CachedKatexLowering;
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/soft_wrap_marker.dart';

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

List<double> _dimensions(BoxNode box) => <double>[
  box.width,
  box.height,
  box.depth,
];

void _checkCachedParity(
  CachedKatexLowering cache,
  MathDocument document, {
  required bool softWrap,
}) {
  final cached = cache.lower(document, softWrap: softWrap);
  final plain = KatexLowering.lower(
    document,
    forEditing: cache.forEditing,
    softWrap: softWrap,
  );
  check(_markerBoundaries(cached)).deepEquals(_markerBoundaries(plain));
  check(_dimensions(renderNodesToBox(cached)))
      .deepEquals(_dimensions(renderNodesToBox(plain)));
  check(_sourceIds(renderNodesToBox(cached)))
      .deepEquals(_sourceIds(renderNodesToBox(plain)));
}

void main() {
  test('cached and uncached wrapped lowering agree for scripts and raw', () {
    final document = mathDocumentFromLatex(r'x^2+\frac{a}{b}+y_1');
    final cache = CachedKatexLowering();
    _checkCachedParity(cache, document, softWrap: true);
  });

  test('changing wrap mode never reuses the other marker layout', () {
    final document = mathDocumentFromLatex(r'x^2+y');
    final cache = CachedKatexLowering();

    final plainFirst = cache.lower(document);
    final wrappedFirst = cache.lower(document, softWrap: true);
    final plainSecond = cache.lower(document, softWrap: false);
    final wrappedSecond = cache.lower(document, softWrap: true);

    check(_markerBoundaries(plainFirst)).isEmpty;
    check(_markerBoundaries(wrappedFirst)).deepEquals([2, 3]);
    check(_markerBoundaries(plainSecond)).isEmpty;
    check(_markerBoundaries(wrappedSecond)).deepEquals([2, 3]);
    check(identical(plainFirst.first, wrappedFirst.first)).isTrue;
    check(identical(wrappedFirst.first, plainSecond.first)).isTrue;
    _checkCachedParity(cache, document, softWrap: true);
    _checkCachedParity(cache, document, softWrap: false);
  });

  test('raw groups and trailing operators keep cached wrapped parity', () {
    final x = SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable);
    final two = SymbolNode(id: 'two', value: '2', kind: SymbolKind.number);
    final script = ScriptNode(id: 'script', superscript: MathSlot([two]));
    final document = MathDocument(
      root: MathSlot([
        x,
        script,
        RawLatexNode(id: 'raw', latex: 'yz'),
        SymbolNode(id: 'plus', value: '+', kind: SymbolKind.operator),
      ]),
    );
    final cache = CachedKatexLowering(forEditing: true);
    final wrapped = cache.lower(document, softWrap: true);
    check(_markerBoundaries(wrapped)).deepEquals([2, 3]);
    check(wrapped.last).isA<HtmlParseNode>();
    check((wrapped.last as HtmlParseNode).attributes['id']).equals('plus');
    _checkCachedParity(cache, document, softWrap: true);
    _checkCachedParity(cache, document, softWrap: false);
  });

  test('leading scripts stay grouped across cached wrap modes', () {
    final document = MathDocument(
      root: MathSlot([
        ScriptNode(
          id: 'leading',
          superscript: MathSlot([
            SymbolNode(id: 'two', value: '2', kind: SymbolKind.number),
          ]),
        ),
        SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
        SymbolNode(id: 'y', value: 'y', kind: SymbolKind.variable),
      ]),
    );
    final cache = CachedKatexLowering();
    final wrapped = cache.lower(document, softWrap: true);
    check(_markerBoundaries(wrapped)).deepEquals([1, 2]);
    _checkCachedParity(cache, document, softWrap: true);
    _checkCachedParity(cache, document, softWrap: false);
  });

  test('empty root wrapped lowering agrees and leaves no cache entries', () {
    final cache = CachedKatexLowering();
    _checkCachedParity(cache, const MathDocument(), softWrap: true);
    check(cache.cachedNodeCount).equals(0);
  });
}
