import 'dart:math';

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

void _checkSameRendering(String source, String encoded) {
  const options = KatexOptions(preserveInlineTags: true);
  final expected = renderToBox(source, options: options);
  final actual = renderToBox(encoded, options: options);
  check(actual.width).isCloseTo(expected.width, 1e-6);
  check(actual.height).isCloseTo(expected.height, 1e-6);
  check(actual.depth).isCloseTo(expected.depth, 1e-6);
  check(_glyphSignature(actual)).deepEquals(_glyphSignature(expected));
}

void _visitNodes(MathSlot slot, void Function(MathNode) visit) {
  for (final node in slot.children) {
    visit(node);
    for (final childSlot in node.slots) {
      _visitNodes(childSlot, visit);
    }
  }
}

void main() {
  group('valid LaTeX is not erased on decode', () {
    const repros = <String>[
      r'x\mathrel{R}y',
      r'x\overset{a}{=}y',
      r'x\stackrel{a}{=}y',
      r'x\xrightarrow{a}y',
      r'x\rule{1em}{1pt}y',
      r'x\hphantom{y}z',
      r'x\mathop{foo}_x y',
      r'x\not= y',
      r'a\not b',
      r'\left( x \middle| y \right)',
      r'a\\b',
      r'x\cr y',
      r'a\\[2pt]b',
      r'\newline',
      r'\mathrel{R}',
      r'\overset{a}{=}',
      r'\xrightarrow{a}',
    ];

    for (final source in repros) {
      test('no empty raw node and identical rendering: $source', () {
        final document = LatexCodec.decode(source);
        _visitNodes(document.root, (node) {
          if (node is RawLatexNode) {
            check(
              node.latex.trim().isNotEmpty,
              because: 'raw node must carry its source',
            ).isTrue;
          }
        });
        final encoded = LatexCodec.encode(document);
        check(
          encoded.contains(r'\phantom{ZZMEB:R}'),
          because: 'empty raw sentinel means content was erased',
        ).isFalse;
        try {
          _checkSameRendering(source, encoded);
        } on KatexParseException {
          // A few sweep inputs (e.g. \middle) are rejected by KaTeX's own
          // renderer; decode fidelity is still checked above.
        }
      });
    }
  });

  group('decode only throws LatexDecodeException', () {
    const crafted = <String>[
      r'\phantom{ZZMEB:Rzzzz}',
      r'\phantom{ZZMEB:B-001}',
      r'\phantom{ZZMEB:Rd800}',
      r'\phantom{ZZMEB:S-1:x}',
      r'\phantom{ZZMEB:Rx}',
      r'\phantom{ZZMEB:Bzzz}',
    ];

    for (final input in crafted) {
      test('crafted sentinel does not leak an internal error: $input', () {
        try {
          LatexCodec.decode(input);
        } on LatexDecodeException {
          // expected for genuinely malformed sentinels
        } catch (error) {
          fail('decode($input) threw ${error.runtimeType}: $error');
        }
      });
    }

    test('fuzzed inputs never throw an internal error', () {
      final random = Random(20261121);
      const alphabet = r'abcXYZ\{}_^&%$#0123456789[]()|,.;:!+-/';
      for (var iteration = 0; iteration < 400; iteration++) {
        final length = random.nextInt(18);
        final buffer = StringBuffer();
        for (var i = 0; i < length; i++) {
          buffer.write(alphabet[random.nextInt(alphabet.length)]);
        }
        final input = buffer.toString();
        try {
          LatexCodec.decode(input);
        } on LatexDecodeException {
          // expected for invalid LaTeX
        } catch (error) {
          fail('decode("$input") threw ${error.runtimeType}: $error');
        }
      }
    });
  });

  group('source reconstruction preserves the construct', () {
    // A width-only check let `\tag{1}` pass with an empty encoding, because
    // both sides rendered at width 0. Assert on the emitted LaTeX itself.
    const cases = <MapEntry<String, String>>[
      MapEntry(r'{a\atop b}', r'\atop'),
      MapEntry(r'\tag{1}', r'\tag{1}'),
      MapEntry(r'\gdef\t{1}', r'\gdef\t{1}'),
      MapEntry(r'\href{https://example.com}{label}', r'\href'),
      MapEntry(r'\char"41', r'\char'),
      MapEntry(r'\begin{array}{c}a\\b\end{array}', r'\begin{array}'),
      MapEntry(r'\begin{Vmatrix}a\\b\end{Vmatrix}', r'\begin{Vmatrix}'),
    ];

    for (final MapEntry(key: source, value: token) in cases) {
      test('round-trip keeps the construct verbatim: $source', () {
        final encoded = LatexCodec.encode(LatexCodec.decode(source));
        check(
          encoded.contains(r'\phantom{ZZMEB:'),
          because: 'construct should stay verbatim raw LaTeX',
        ).isFalse;
        check(
          encoded.contains(token),
          because: 'the source token "$token" must survive encoding',
        ).isTrue;
        _checkSameRendering(source, encoded);
      });
    }

    test(r'a\tag{1} keeps the leading atom and the tag', () {
      final encoded = LatexCodec.encode(LatexCodec.decode(r'a\tag{1}'));
      check(encoded).equals(r'a\tag{1}');
    });

    test(r'a\gdef\t{1} keeps the leading atom and the macro', () {
      final encoded = LatexCodec.encode(LatexCodec.decode(r'a\gdef\t{1}'));
      check(encoded).equals(r'a\gdef\t{1}');
    });
  });

  group('single-character scripts must be safe', () {
    test('a percent script does not comment out following atoms', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
          ScriptNode(
            id: 'script',
            superscript: MathSlot(<MathNode>[
              SymbolNode(id: 'percent', value: '%', kind: SymbolKind.text),
            ]),
          ),
          SymbolNode(id: 'y', value: 'y', kind: SymbolKind.variable),
        ]),
      );
      final encoded = LatexCodec.encode(document);
      check(
        encoded.contains('^%'),
        because: 'an unbraced % would comment out the rest',
      ).isFalse;
    });
  });
}
