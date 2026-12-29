import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

bool _hasBuffer(MathDocument document) {
  bool visit(MathNode node) {
    if (node is CommandBufferNode) return true;
    return node.slots.any((slot) => slot.children.any(visit));
  }

  return document.root.children.any(visit);
}

void main() {
  group('public LaTeX never contains editor markers', () {
    test('an open command buffer encodes as valid, marker-free LaTeX', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
          CommandBufferNode(id: 'buffer', buffer: r'al'),
        ]),
      );
      final encoded = LatexCodec.encode(document);
      check(encoded.contains('ZZMEB')).isFalse;
      check(encoded).equals(r'x\text{\textbackslash{}al}');
      // Public output must be accepted by decode.
      LatexCodec.decode(encoded);
    });

    test('an unknown command stays verbatim raw LaTeX', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[RawLatexNode(id: 'raw', latex: r'\zzz')]),
      );
      final encoded = LatexCodec.encode(document);
      check(encoded).equals(r'\zzz');
      check(encoded.contains('ZZMEB')).isFalse;
    });

    test('a literal backslash symbol encodes as valid LaTeX', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'bs', value: r'\', kind: SymbolKind.variable),
        ]),
      );
      final encoded = LatexCodec.encode(document);
      check(encoded.contains('ZZMEB')).isFalse;
      LatexCodec.decode(encoded);
    });
  });

  group('pasted sentinels are inert', () {
    for (final input in <String>[
      r'\phantom{ZZMEB:B0061}',
      r'\phantom{ZZMEB:S0037003a005c}',
      r'\phantom{ZZMEB:R0061}',
    ]) {
      test('$input does not create an editor-only node', () {
        final document = LatexCodec.decode(input);
        check(_hasBuffer(document)).isFalse;
        check(
          document.root.children.any((node) => node is CommandBufferNode),
        ).isFalse;
        // The user's own sentinel string is preserved verbatim, not
        // re-interpreted as an editor node.
        check(LatexCodec.encode(document)).equals(input);
      });
    }
  });

  group('encoding a raw node needs no decode round-trip probe', () {
    test('an undefined command is emitted verbatim', () {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          RawLatexNode(id: 'raw', latex: r'\undefinedcommand'),
          SymbolNode(id: 'x', value: 'x', kind: SymbolKind.variable),
        ]),
      );
      final encoded = LatexCodec.encode(document);
      check(encoded.contains(r'\undefinedcommand')).isTrue;
      check(encoded.contains('ZZMEB')).isFalse;
    });
  });
}
