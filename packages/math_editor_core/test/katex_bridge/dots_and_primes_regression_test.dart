import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

bool _isWholeDocumentRaw(MathDocument document) {
  final children = document.root.children;
  return children.length == 1 && children.single is RawLatexNode;
}

void _checkStructuredAndCorrect(String source) {
  final document = LatexCodec.decode(source);
  check(
    _isWholeDocumentRaw(document),
    because: 'must not collapse $source to one raw atom',
  ).isFalse;
  final encoded = LatexCodec.encode(document);
  check(
    LatexCodec.encode(LatexCodec.decode(encoded)),
    because: 'round-trip idempotence for $source',
  ).equals(encoded);
  final lowered = renderNodesToBox(KatexLowering.lower(document));
  final direct = renderToBox(source);
  for (final measurement in <String, double>{
    'width': lowered.width,
    'height': lowered.height,
    'depth': lowered.depth,
  }.entries) {
    final expected = switch (measurement.key) {
      'width' => direct.width,
      'height' => direct.height,
      _ => direct.depth,
    };
    check(
      (measurement.value - expected).abs(),
      because: '${measurement.key} of lowered $source vs direct KaTeX',
    ).isLessThan(1e-6);
  }
}

/// Code points of every glyph in [box], in tree order.
List<int> _glyphCodes(BoxNode box) {
  final out = <int>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text):
        out.addAll(text.runes);
      case HBoxNode(:final children):
      case SpanNode(:final children):
        children.forEach(visit);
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
  return out;
}

const _ldots = 0x2026;
const _cdots = 0x22EF;

void main() {
  group('inputs must not collapse or change dimensions', () {
    const inputs = <String>[
      r'\dots',
      '{}x',
      r'\sin x{}',
      r'y{ab}',
      r'x{ab}',
      r'\dots\frac{a}{b}',
      r'\dots\sqrt{x}f',
      r'\dots\begin{pmatrix}a&b\\c&d\end{pmatrix}',
      r'x\dots',
      r'=\dots',
      r'\ln\dots',
    ];
    for (final source in inputs) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });

  group('further inputs', () {
    for (final source in <String>[
      r'\lim_{x\to0}+{ab}^2\sin x^2',
      r'\sin x\sqrt{x}_i^{\frac{}{}}',
    ]) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }
  });

  group(r'\dots contexts stay structured', () {
    for (final source in <String>[
      r'\dots!',
      r'\dots!x',
      r'\dots!\ln',
      r'\dots!\frac{a}{b}',
      r'\dots!!\ln',
      r'x\dots!y',
      r'x\dots!\ln',
      r'\dots\int',
      r'\dots\oint x',
      r'\dotsx',
    ]) {
      test('structured and KaTeX-equal: $source', () {
        _checkStructuredAndCorrect(source);
      });
    }

    // The canonical token check treats every context-dependent ellipsis as
    // one token; the glyph KaTeX resolves must still match exactly.
    for (final (source, glyph) in <(String, int)>[
      (r'\dots!', _ldots),
      (r'x\dots!y', _ldots),
      (r'\dots!\ln', _ldots),
      (r'\dots+', _cdots),
      (r'\dots\int', _cdots),
      (r'\dots\le', _cdots),
      (r'\dots,', _ldots),
      (r'\dotsx', _ldots),
    ]) {
      test('lowered glyph equals KaTeX glyph: $source', () {
        final document = LatexCodec.decode(source);
        check(_isWholeDocumentRaw(document)).isFalse;
        final direct = _glyphCodes(renderToBox(source));
        check(direct, because: 'KaTeX resolves $source').contains(glyph);
        check(
          _glyphCodes(renderNodesToBox(KatexLowering.lower(document))),
          because: 'lowered glyphs for $source',
        ).deepEquals(direct);
        final encoded = LatexCodec.encode(document);
        check(
          _glyphCodes(renderToBox(encoded)),
          because: 'encoded $encoded glyphs for $source',
        ).deepEquals(direct);
      });
    }
  });
}
