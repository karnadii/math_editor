import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

List<String> _glyphSignature(BoxNode box) {
  final result = <String>[];
  void visit(BoxNode node) {
    switch (node) {
      case GlyphNode(:final text, :final font, :final size):
        result.add('$text|${font.fontName}|$size');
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
  return result;
}

void _checksame(String source, String encoded) {
  final expected = renderToBox(source);
  final actual = renderToBox(encoded);
  check(actual.width).isCloseTo(expected.width, 1e-6);
  check(actual.height).isCloseTo(expected.height, 1e-6);
  check(actual.depth).isCloseTo(expected.depth, 1e-6);
  check(_glyphSignature(actual)).deepEquals(_glyphSignature(expected));
}

String _reencode(String source) => LatexCodec.encode(LatexCodec.decode(source));

void main() {
  group('delimiters are separated from their body', () {
    for (final source in <String>[
      r'\left\langle x \right\rangle',
      r'\left\lfloor x \right\rfloor',
      r'\left\lceil x \right\rceil',
      r'\left\langle a\right\rangle b',
    ]) {
      test('round-trip: $source', () {
        final encoded = _reencode(source);
        check(encoded.contains(r'\phantom{ZZMEB:')).isFalse;
        // The canonical form must itself decode.
        LatexCodec.decode(encoded);
        _checksame(source, encoded);
      });
    }
  });

  group('limit modifiers survive', () {
    test(r'\int\limits_0^1 f keeps \limits', () {
      final encoded = _reencode(r'\int\limits_0^1 f');
      check(encoded.contains(r'\limits')).isTrue;
      _checksame(r'\int\limits_0^1 f', encoded);
    });
  });

  group('scripts after BigOp/Function keep their empty base', () {
    for (final source in <String>[r'\sum_i{}^2', r'\sin{}^2', r'\lim{}_x']) {
      test('round-trip: $source', () {
        _checksame(source, _reencode(source));
      });
    }
  });

  group('math-mode characters inside \\text are preserved', () {
    test(r'\text{$x$} does not become a sentinel', () {
      final encoded = _reencode(r'\text{$x$}');
      check(encoded.contains(r'\phantom{ZZMEB:')).isFalse;
      _checksame(r'\text{$x$}', encoded);
    });
  });

  group('text-mode special characters are escaped', () {
    const specials = <String>['%', '&', '#', '_', '^', '{', '}', '~'];
    for (final character in specials) {
      test('text symbol "$character" survives an encode/decode cycle', () {
        final document = MathDocument(
          root: MathSlot(<MathNode>[
            TextNode(
              id: 'text',
              body: MathSlot(<MathNode>[
                SymbolNode(id: 'a', value: 'a', kind: SymbolKind.text),
                SymbolNode(
                  id: 'special',
                  value: character,
                  kind: SymbolKind.text,
                ),
                SymbolNode(id: 'b', value: 'b', kind: SymbolKind.text),
              ]),
            ),
          ]),
        );
        final encoded = LatexCodec.encode(document);
        final decoded = LatexCodec.decode(encoded).root.children.single;
        check(decoded).isA<TextNode>();
        final values = (decoded as TextNode).body.children
            .map((node) => (node as SymbolNode).value)
            .join();
        check(values).equals('a${character}b');
      });
    }

    test('newlines and repeated spaces round-trip', () {
      const text = 'a  b\nc';
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          TextNode(
            id: 'text',
            body: MathSlot(<MathNode>[
              for (var i = 0; i < text.length; i++)
                SymbolNode(id: 't$i', value: text[i], kind: SymbolKind.text),
            ]),
          ),
        ]),
      );
      final decoded = LatexCodec.decode(
        LatexCodec.encode(document),
      ).root.children.single;
      final values = (decoded as TextNode).body.children
          .map((node) => (node as SymbolNode).value)
          .join();
      check(values).equals(text);
    });
  });
}
