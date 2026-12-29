import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show EditorActions, KatexLowering, SmartInput;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:math_editor_core/src/katex_bridge/chemistry.dart';
import 'package:test/test.dart';

SymbolNode _prime(String id) =>
    SymbolNode(id: id, value: r'\prime', kind: SymbolKind.variable);

SymbolNode _symbol(String id, String value) => SymbolNode(
  id: id,
  value: value,
  kind: RegExp(r'^[0-9]+$').hasMatch(value)
      ? SymbolKind.number
      : SymbolKind.variable,
);

MathSlot _mixed(String id, MathNode remainder) =>
    MathSlot(<MathNode>[_prime('$id-prime'), remainder]);

ScriptNode _lastScript(MathDocument document) =>
    document.root.children.last as ScriptNode;

ScriptNode _cleared(ScriptNode script) =>
    script.withSlot(0, MathSlot.empty) as ScriptNode;

MathDocument _documentWith(ScriptNode script) =>
    MathDocument(root: MathSlot(<MathNode>[_symbol('base', 'x'), script]));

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

void _checkLoweredBox(
  MathDocument document,
  String reference, {
  required String because,
}) {
  final actual = renderNodesToBox(KatexLowering.lower(document));
  final expected = renderToBox(reference);
  check(actual.width, because: because).isCloseTo(expected.width, 1e-6);
  check(actual.height, because: because).isCloseTo(expected.height, 1e-6);
  check(actual.depth, because: because).isCloseTo(expected.depth, 1e-6);
  check(
    _boxSignature(actual),
    because: because,
  ).equals(_boxSignature(expected));
}

void main() {
  group('explicit mixed-prime style is a shape invariant', () {
    test('a mixed leading-prime superscript keeps the explicit style', () {
      final script = ScriptNode(
        id: 's',
        superscript: _mixed('a', _symbol('r', r'\alpha')),
        explicitPrimeGroup: true,
      );
      check(script.explicitPrimeGroup).isTrue;
    });

    test('the style cannot be stored without a mixed leading-prime prefix', () {
      final cases = <String, ScriptNode>{
        'empty superscript': ScriptNode(
          id: 's',
          superscript: MathSlot.empty,
          explicitPrimeGroup: true,
        ),
        'no primes': ScriptNode(
          id: 's',
          superscript: MathSlot(<MathNode>[_symbol('r', r'\alpha')]),
          explicitPrimeGroup: true,
        ),
        'pure prime run': ScriptNode(
          id: 's',
          superscript: MathSlot(<MathNode>[_prime('p1'), _prime('p2')]),
          explicitPrimeGroup: true,
        ),
        'prime only after a remainder': ScriptNode(
          id: 's',
          superscript: MathSlot(<MathNode>[_symbol('r', '2'), _prime('p1')]),
          explicitPrimeGroup: true,
        ),
        'missing superscript': ScriptNode(
          id: 's',
          subscript: MathSlot(<MathNode>[_symbol('i', 'i')]),
          explicitPrimeGroup: true,
        ),
      };
      for (final entry in cases.entries) {
        check(entry.value.explicitPrimeGroup, because: entry.key).isFalse;
      }
    });
  });

  group('withSlot prime-style lifecycle', () {
    test('clearing the superscript forgets the explicit style', () {
      final decoded = _lastScript(LatexCodec.decode(r'x^{\prime\alpha}'));
      check(decoded.explicitPrimeGroup).isTrue;

      final cleared = _cleared(decoded);
      check(cleared.superscript).equals(MathSlot.empty);
      check(cleared.explicitPrimeGroup).isFalse;

      final retyped =
          cleared.withSlot(0, _mixed('b', _symbol('r2', '2'))) as ScriptNode;
      check(retyped.explicitPrimeGroup).isFalse;

      final document = _documentWith(retyped);
      check(LatexCodec.encode(document)).equals(r"x'^2");
      _checkLoweredBox(document, r"x'^2", because: 'rebuilt shorthand');
    });

    test('clearing then retyping through editing actions stays shorthand', () {
      final decoded = LatexCodec.decode(r'x^{\prime\alpha}');
      final script = _lastScript(decoded);
      final base = decoded.root.children.first;
      final cleared = _cleared(script);
      final document = MathDocument(root: MathSlot(<MathNode>[base, cleared]));
      var state = EditorState(
        document: document,
        selection: MathSelection.collapsed(
          MathPosition(
            slotPath: <SlotSegment>[SlotSegment(cleared.id, 0)],
            offset: 0,
          ),
        ),
      );
      final ids = SequentialIdGenerator(start: 100);
      state = EditorActions.insertSymbol(state, r'\prime', ids: ids);
      state = EditorActions.insertSymbol(state, '2', ids: ids);

      final retyped = _lastScript(state.document);
      check(retyped.explicitPrimeGroup).isFalse;
      check(LatexCodec.encode(state.document)).equals(r"x'^2");
      _checkLoweredBox(state.document, r"x'^2", because: 'typed shorthand');
    });

    test('losing the leading primes forgets the explicit style', () {
      final decoded = _lastScript(LatexCodec.decode(r'x^{\prime\alpha}'));
      final remainderOnly =
          decoded.withSlot(0, MathSlot(<MathNode>[_symbol('r', r'\alpha')]))
              as ScriptNode;
      check(remainderOnly.explicitPrimeGroup).isFalse;

      final document = _documentWith(remainderOnly);
      check(LatexCodec.encode(document)).equals(r'x^{\alpha}');
      _checkLoweredBox(document, r'x^{\alpha}', because: 'remainder only');
    });

    test('a pure prime run forgets the explicit style', () {
      final decoded = _lastScript(LatexCodec.decode(r'x^{\prime\alpha}'));
      final pure =
          decoded.withSlot(0, MathSlot(<MathNode>[_prime('p1'), _prime('p2')]))
              as ScriptNode;
      check(pure.explicitPrimeGroup).isFalse;

      final document = _documentWith(pure);
      check(LatexCodec.encode(document)).equals(r"x''");
      _checkLoweredBox(document, r"x''", because: 'pure prime run');
    });

    test('editing only the remainder preserves the explicit style', () {
      final decoded = _lastScript(LatexCodec.decode(r'x^{\prime\alpha}'));
      final edited =
          decoded.withSlot(0, _mixed('b', _symbol('r', r'\beta')))
              as ScriptNode;
      check(edited.explicitPrimeGroup).isTrue;

      final document = _documentWith(edited);
      check(LatexCodec.encode(document)).equals(r'x^{\prime\beta}');
      _checkLoweredBox(
        document,
        r'x^{\prime\beta}',
        because: 'edited explicit remainder',
      );
    });

    test('editing only the subscript preserves the explicit style', () {
      final decoded = _lastScript(LatexCodec.decode(r'x^{\prime\alpha}_i'));
      final edited =
          decoded.withSlot(1, MathSlot(<MathNode>[_symbol('j', 'j')]))
              as ScriptNode;
      check(edited.explicitPrimeGroup).isTrue;

      final document = _documentWith(edited);
      check(LatexCodec.encode(document)).equals(r'x^{\prime\alpha}_j');
      _checkLoweredBox(
        document,
        r'x^{\prime\alpha}_j',
        because: 'edited subscript',
      );
    });

    test('SmartInput adding a subscript preserves the explicit style', () {
      final decoded = LatexCodec.decode(r'x^{\prime\alpha}');
      final script = _lastScript(decoded);
      final document = MathDocument(
        root: MathSlot(<MathNode>[decoded.root.children.first, script]),
      );
      final state = SmartInput.applyScript(
        EditorState(
          document: document,
          selection: MathSelection.collapsed(MathPosition(offset: 2)),
        ),
        superscript: false,
      );
      final updated = _lastScript(state.document);
      check(updated.explicitPrimeGroup).isTrue;
      check(updated.subscript).equals(MathSlot.empty);
    });

    test('chemistry scripts follow the same lifecycle', () {
      final decodedDocument = LatexCodec.decode(r'\ce{H2O}^{\prime\alpha}');
      final decoded = _lastScript(decodedDocument);
      check(decoded.explicitPrimeGroup).isTrue;
      final h2o = ChemistryTranslator.translateBody('H2O');

      final edited =
          decoded.withSlot(0, _mixed('b', _symbol('r', r'\beta')))
              as ScriptNode;
      check(edited.explicitPrimeGroup).isTrue;
      final document = MathDocument(
        root: MathSlot(<MathNode>[decodedDocument.root.children.first, edited]),
      );
      check(LatexCodec.encode(document)).equals(r'\ce{H2O}^{\prime\beta}');
      _checkLoweredBox(
        document,
        '{$h2o}^{\\prime\\beta}',
        because: 'chemistry explicit remainder',
      );

      final cleared = _cleared(edited);
      check(cleared.explicitPrimeGroup).isFalse;
      final clearedDocument = MathDocument(
        root: MathSlot(<MathNode>[
          decodedDocument.root.children.first,
          cleared.withSlot(0, _mixed('c', _symbol('r3', '2'))) as ScriptNode,
        ]),
      );
      check(LatexCodec.encode(clearedDocument)).equals(r"\ce{H2O}'^2");
      _checkLoweredBox(
        clearedDocument,
        "{$h2o}'^2",
        because: 'chemistry rebuilt shorthand',
      );
    });
  });
}
