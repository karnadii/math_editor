import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathNode _sym(String id) =>
    SymbolNode(id: id, value: 'x', kind: SymbolKind.variable);

MathSlot _slot(String id) => MathSlot([_sym(id)]);

List<String> _slotIds(MathNode node) =>
    node.slots.map((slot) => slot.children.single.id).toList();

void main() {
  group('MathNode.slots', () {
    test('leaf nodes have no editable slots', () {
      check(
        SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable).slots,
      ).isEmpty;
      check(FunctionNode(id: 'n1', name: 'sin').slots).isEmpty;
      check(RawLatexNode(id: 'n1', latex: r'\binom{n}{k}').slots).isEmpty;
    });

    test('FractionNode exposes numerator then denominator', () {
      final node = FractionNode(
        id: 'n1',
        numerator: _slot('n2'),
        denominator: _slot('n3'),
      );
      check(_slotIds(node)).deepEquals(['n2', 'n3']);
      check(() => node.slots.add(MathSlot.empty)).throws<UnsupportedError>();
    });

    test('RadicalNode exposes optional index then radicand', () {
      final withIndex = RadicalNode(
        id: 'n1',
        index: _slot('n2'),
        radicand: _slot('n3'),
      );
      final squareRoot = RadicalNode(id: 'n4', radicand: _slot('n5'));
      check(_slotIds(withIndex)).deepEquals(['n2', 'n3']);
      check(_slotIds(squareRoot)).deepEquals(['n5']);
    });

    test('ScriptNode exposes superscript then subscript', () {
      final both = ScriptNode(
        id: 'n1',
        superscript: _slot('n2'),
        subscript: _slot('n3'),
      );
      final superOnly = ScriptNode(id: 'n4', superscript: _slot('n5'));
      final subOnly = ScriptNode(id: 'n6', subscript: _slot('n7'));
      check(_slotIds(both)).deepEquals(['n2', 'n3']);
      check(_slotIds(superOnly)).deepEquals(['n5']);
      check(_slotIds(subOnly)).deepEquals(['n7']);
    });

    test('DelimiterNode exposes its body', () {
      final node = DelimiterNode(
        id: 'n1',
        left: '(',
        right: ')',
        body: _slot('n2'),
      );
      check(_slotIds(node)).deepEquals(['n2']);
    });

    test('BigOpNode exposes lower then upper limit', () {
      final both = BigOpNode(
        id: 'n1',
        operator: r'\sum',
        lower: _slot('n2'),
        upper: _slot('n3'),
      );
      final lowerOnly = BigOpNode(
        id: 'n4',
        operator: r'\int',
        lower: _slot('n5'),
      );
      final upperOnly = BigOpNode(
        id: 'n6',
        operator: r'\lim',
        upper: _slot('n7'),
      );
      check(_slotIds(both)).deepEquals(['n2', 'n3']);
      check(_slotIds(lowerOnly)).deepEquals(['n5']);
      check(_slotIds(upperOnly)).deepEquals(['n7']);
    });

    test('TextNode exposes its body', () {
      final node = TextNode(id: 'n1', body: _slot('n2'));
      check(_slotIds(node)).deepEquals(['n2']);
    });
  });

  group('MathNode.withSlot', () {
    test('path-copies only the replaced slot and keeps the node id', () {
      final numerator = _slot('n2');
      final denominator = _slot('n3');
      final node = FractionNode(
        id: 'n1',
        numerator: numerator,
        denominator: denominator,
      );
      final newNumerator = _slot('n9');
      final updated = node.withSlot(0, newNumerator) as FractionNode;

      check(identical(node, updated)).isFalse;
      check(updated.id).equals('n1');
      check(updated.numerator).equals(newNumerator);
      check(identical(updated.numerator, newNumerator)).isTrue;
      check(identical(updated.denominator, denominator)).isTrue;

      final second = node.withSlot(1, newNumerator) as FractionNode;
      check(identical(second.numerator, numerator)).isTrue;
      check(second.denominator).equals(newNumerator);
    });

    test('RadicalNode maps indices in navigation order', () {
      final index = _slot('n2');
      final radicand = _slot('n3');
      final node = RadicalNode(id: 'n1', index: index, radicand: radicand);
      final replacement = _slot('n9');

      final newIndex = node.withSlot(0, replacement) as RadicalNode;
      check(newIndex.index).equals(replacement);
      check(identical(newIndex.radicand, radicand)).isTrue;
      check(newIndex.id).equals('n1');

      final newRadicand = node.withSlot(1, replacement) as RadicalNode;
      check(identical(newRadicand.index, index)).isTrue;
      check(newRadicand.radicand).equals(replacement);

      final square = RadicalNode(id: 'n4', radicand: radicand);
      final newSquareRadicand = square.withSlot(0, replacement) as RadicalNode;
      check(newSquareRadicand.index).isNull;
      check(newSquareRadicand.radicand).equals(replacement);
      check(() => square.withSlot(1, replacement)).throws<RangeError>();
    });

    test('ScriptNode maps indices in navigation order', () {
      final sup = _slot('n2');
      final sub = _slot('n3');
      final node = ScriptNode(id: 'n1', superscript: sup, subscript: sub);
      final replacement = _slot('n9');

      final newSup = node.withSlot(0, replacement) as ScriptNode;
      check(newSup.superscript).equals(replacement);
      check(identical(newSup.subscript, sub)).isTrue;

      final newSub = node.withSlot(1, replacement) as ScriptNode;
      check(identical(newSub.superscript, sup)).isTrue;
      check(newSub.subscript).equals(replacement);

      final superOnly = ScriptNode(id: 'n4', superscript: sup);
      check(() => superOnly.withSlot(1, replacement)).throws<RangeError>();
      final subOnly = ScriptNode(id: 'n5', subscript: sub);
      check(
        (subOnly.withSlot(0, replacement) as ScriptNode).subscript,
      ).equals(replacement);
    });

    test('BigOpNode maps limits in navigation order', () {
      final lower = _slot('n2');
      final upper = _slot('n3');
      final node = BigOpNode(
        id: 'n1',
        operator: r'\sum',
        lower: lower,
        upper: upper,
      );
      final replacement = _slot('n9');
      final newLower = node.withSlot(0, replacement) as BigOpNode;
      check(newLower.lower).equals(replacement);
      check(identical(newLower.upper, upper)).isTrue;
      check(newLower.operator).equals(r'\sum');

      final newUpper = node.withSlot(1, replacement) as BigOpNode;
      check(identical(newUpper.lower, lower)).isTrue;
      check(newUpper.upper).equals(replacement);

      final lowerOnly = BigOpNode(id: 'n4', operator: r'\int', lower: lower);
      check(() => lowerOnly.withSlot(1, replacement)).throws<RangeError>();
    });

    test('single-slot nodes replace their only slot', () {
      final body = _slot('n2');
      final replacement = _slot('n9');

      final delimiter = DelimiterNode(
        id: 'n1',
        left: r'\left(',
        right: r'\right)',
        body: body,
      );
      final newDelimiter = delimiter.withSlot(0, replacement) as DelimiterNode;
      check(newDelimiter.body).equals(replacement);
      check(newDelimiter.left).equals(r'\left(');
      check(newDelimiter.right).equals(r'\right)');
      check(newDelimiter.id).equals('n1');

      final text = TextNode(id: 'n3', body: body);
      check(
        (text.withSlot(0, replacement) as TextNode).body,
      ).equals(replacement);
    });

    test('invalid indices throw for every node kind', () {
      final leaf = SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable);
      final fraction = FractionNode(
        id: 'n2',
        numerator: MathSlot.empty,
        denominator: MathSlot.empty,
      );
      final nodes = <MathNode>[
        leaf,
        FunctionNode(id: 'n3', name: 'sin'),
        RawLatexNode(id: 'n4', latex: 'x'),
        fraction,
        RadicalNode(id: 'n5', radicand: MathSlot.empty),
        ScriptNode(id: 'n6', superscript: MathSlot.empty),
        DelimiterNode(id: 'n7', left: '(', right: ')', body: MathSlot.empty),
        BigOpNode(id: 'n8', operator: r'\sum'),
        TextNode(id: 'n9', body: MathSlot.empty),
      ];
      for (final node in nodes) {
        check(
          () => node.withSlot(-1, MathSlot.empty),
          because: '${node.runtimeType} at -1',
        ).throws<RangeError>();
        check(
          () => node.withSlot(node.slots.length, MathSlot.empty),
          because: '${node.runtimeType} at ${node.slots.length}',
        ).throws<RangeError>();
      }
    });
  });

  group('MathNode invariants', () {
    test('ScriptNode requires at least one script slot', () {
      check(() => ScriptNode(id: 'n1')).throws<ArgumentError>();
      check(
        ScriptNode(id: 'n2', superscript: MathSlot.empty).slots.length,
      ).equals(1);
      check(
        ScriptNode(id: 'n3', subscript: MathSlot.empty).slots.length,
      ).equals(1);
    });
  });

  group('MathNode equality', () {
    test('structural == and hashCode include ids', () {
      final a = SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable);
      final b = SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable);
      final otherId = SymbolNode(
        id: 'n2',
        value: 'x',
        kind: SymbolKind.variable,
      );

      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(a == otherId).isFalse;

      final fractionA = FractionNode(
        id: 'n3',
        numerator: _slot('n4'),
        denominator: MathSlot.empty,
      );
      final fractionB = FractionNode(
        id: 'n3',
        numerator: _slot('n4'),
        denominator: MathSlot.empty,
      );
      check(fractionA).equals(fractionB);
      check(fractionA.hashCode).equals(fractionB.hashCode);
    });

    test('equalsIgnoringIds ignores ids at every depth', () {
      final a = FractionNode(
        id: 'n1',
        numerator: MathSlot([ScriptNode(id: 'n2', superscript: _slot('n3'))]),
        denominator: MathSlot([
          RadicalNode(id: 'n4', index: _slot('n5'), radicand: _slot('n6')),
        ]),
      );
      final b = FractionNode(
        id: 'n90',
        numerator: MathSlot([ScriptNode(id: 'n91', superscript: _slot('n92'))]),
        denominator: MathSlot([
          RadicalNode(id: 'n93', index: _slot('n94'), radicand: _slot('n95')),
        ]),
      );

      check(a.equalsIgnoringIds(b)).isTrue;
      check(a == b).isFalse;
      check(a.equalsIgnoringIds(a)).isTrue;
    });

    test('equalsIgnoringIds still compares all other fields', () {
      final base = SymbolNode(id: 'n1', value: 'x', kind: SymbolKind.variable);
      check(
        base.equalsIgnoringIds(
          SymbolNode(id: 'n2', value: 'y', kind: SymbolKind.variable),
        ),
      ).isFalse;
      check(
        base.equalsIgnoringIds(
          SymbolNode(id: 'n2', value: 'x', kind: SymbolKind.number),
        ),
      ).isFalse;
      check(base.equalsIgnoringIds(FunctionNode(id: 'n2', name: 'x'))).isFalse;

      check(
        RadicalNode(id: 'n1', radicand: _slot('n2')).equalsIgnoringIds(
          RadicalNode(id: 'n3', index: _slot('n4'), radicand: _slot('n2')),
        ),
      ).isFalse;
      check(
        DelimiterNode(
          id: 'n1',
          left: '(',
          right: ')',
          body: MathSlot.empty,
        ).equalsIgnoringIds(
          DelimiterNode(id: 'n2', left: '[', right: ']', body: MathSlot.empty),
        ),
      ).isFalse;
      check(
        BigOpNode(
          id: 'n1',
          operator: r'\sum',
        ).equalsIgnoringIds(BigOpNode(id: 'n2', operator: r'\int')),
      ).isFalse;
      check(
        FunctionNode(
          id: 'n1',
          name: 'sin',
        ).equalsIgnoringIds(FunctionNode(id: 'n2', name: 'cos')),
      ).isFalse;
      check(
        TextNode(
          id: 'n1',
          body: MathSlot([
            SymbolNode(id: 'n2', value: 'a', kind: SymbolKind.text),
          ]),
        ).equalsIgnoringIds(
          TextNode(
            id: 'n3',
            body: MathSlot([
              SymbolNode(id: 'n4', value: 'b', kind: SymbolKind.text),
            ]),
          ),
        ),
      ).isFalse;
      check(
        RawLatexNode(
          id: 'n1',
          latex: 'a',
        ).equalsIgnoringIds(RawLatexNode(id: 'n2', latex: 'b')),
      ).isFalse;
      check(
        ScriptNode(
          id: 'n1',
          superscript: _slot('a'),
        ).equalsIgnoringIds(ScriptNode(id: 'n2', subscript: _slot('a'))),
      ).isFalse;
    });
  });
}
