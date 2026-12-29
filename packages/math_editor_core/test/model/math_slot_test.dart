import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathNode _symbol(String id) =>
    SymbolNode(id: id, value: 'x', kind: SymbolKind.variable);

List<String> _ids(MathSlot slot) =>
    slot.children.map((node) => node.id).toList();

void main() {
  group('MathSlot', () {
    test('empty is empty and has no children', () {
      check(MathSlot.empty.isEmpty).isTrue;
      check(MathSlot.empty.length).equals(0);
      check(MathSlot.empty.children).isEmpty;
      check(MathSlot().isEmpty).isTrue;
    });

    test('children are unmodifiable and defensively copied', () {
      final source = <MathNode>[_symbol('n1')];
      final slot = MathSlot(source);
      source.add(_symbol('n2'));

      check(slot.length).equals(1);
      check(_ids(slot)).deepEquals(['n1']);
      check(() => slot.children.add(_symbol('n3'))).throws<UnsupportedError>();
      check(() => slot.children.clear()).throws<UnsupportedError>();
      check(() => slot.children[0] = _symbol('n4')).throws<UnsupportedError>();
    });

    test('replaceRange returns a new slot and leaves the original intact', () {
      final slot = MathSlot([_symbol('n1'), _symbol('n2')]);
      final replacement = _symbol('n3');
      final updated = slot.replaceRange(1, 2, [replacement]);

      check(identical(slot, updated)).isFalse;
      check(_ids(updated)).deepEquals(['n1', 'n3']);
      check(_ids(slot)).deepEquals(['n1', 'n2']);
      check(() => updated.children.add(replacement)).throws<UnsupportedError>();
    });

    test('replaceRange supports insertion, deletion and empty results', () {
      final slot = MathSlot([_symbol('n1'), _symbol('n2')]);
      check(
        _ids(slot.replaceRange(1, 1, [_symbol('n3')])),
      ).deepEquals(['n1', 'n3', 'n2']);
      check(_ids(slot.replaceRange(0, 2, const []))).deepEquals([]);
      check(slot.replaceRange(0, 2, const []).isEmpty).isTrue;
      check(() => slot.replaceRange(-1, 0, const [])).throws<RangeError>();
      check(() => slot.replaceRange(0, 3, const [])).throws<RangeError>();
    });

    test('structural equality includes node ids', () {
      final a = MathSlot([_symbol('n1'), _symbol('n2')]);
      final b = MathSlot([_symbol('n1'), _symbol('n2')]);
      final c = MathSlot([_symbol('n1'), _symbol('n9')]);

      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(a == c).isFalse;
      check(MathSlot.empty).equals(MathSlot());
    });

    test('equalsIgnoringIds compares nested structure without ids', () {
      final a = MathSlot([_symbol('n1'), _symbol('n2')]);
      final b = MathSlot([_symbol('n7'), _symbol('n8')]);
      check(a.equalsIgnoringIds(b)).isTrue;

      final nestedA = MathSlot([
        FractionNode(
          id: 'n3',
          numerator: MathSlot([_symbol('n1')]),
          denominator: MathSlot.empty,
        ),
      ]);
      final nestedB = MathSlot([
        FractionNode(
          id: 'n99',
          numerator: MathSlot([_symbol('n42')]),
          denominator: MathSlot.empty,
        ),
      ]);
      check(nestedA.equalsIgnoringIds(nestedB)).isTrue;
      check(nestedA == nestedB).isFalse;
      check(a.equalsIgnoringIds(MathSlot([_symbol('n7')]))).isFalse;
    });
  });
}
