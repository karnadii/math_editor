import 'package:checks/checks.dart';
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

MathNode _sym(String id) =>
    SymbolNode(id: id, value: 'x', kind: SymbolKind.variable);

void main() {
  group('MathDocument', () {
    test('root defaults to an empty slot', () {
      const document = MathDocument();
      check(document.root).equals(MathSlot.empty);
      check(document.root.isEmpty).isTrue;
    });

    test('holds its root slot', () {
      final root = MathSlot([_sym('n1')]);
      final document = MathDocument(root: root);
      check(document.root).equals(root);
      check(document.root.length).equals(1);
    });

    test('structural == and hashCode include node ids', () {
      final a = MathDocument(root: MathSlot([_sym('n1')]));
      final b = MathDocument(root: MathSlot([_sym('n1')]));
      final c = MathDocument(root: MathSlot([_sym('n2')]));

      check(a).equals(b);
      check(a.hashCode).equals(b.hashCode);
      check(a == c).isFalse;
      check(const MathDocument()).equals(const MathDocument());
    });

    test('equalsIgnoringIds compares the whole tree without ids', () {
      final a = MathDocument(
        root: MathSlot([
          FractionNode(
            id: 'n1',
            numerator: MathSlot([_sym('n2')]),
            denominator: MathSlot([
              ScriptNode(id: 'n3', subscript: MathSlot([_sym('n4')])),
            ]),
          ),
        ]),
      );
      final b = MathDocument(
        root: MathSlot([
          FractionNode(
            id: 'n90',
            numerator: MathSlot([_sym('n91')]),
            denominator: MathSlot([
              ScriptNode(id: 'n92', subscript: MathSlot([_sym('n93')])),
            ]),
          ),
        ]),
      );
      final c = MathDocument(
        root: MathSlot([
          FractionNode(
            id: 'n90',
            numerator: MathSlot([_sym('n91')]),
            denominator: MathSlot([
              ScriptNode(id: 'n92', superscript: MathSlot([_sym('n93')])),
            ]),
          ),
        ]),
      );

      check(a.equalsIgnoringIds(b)).isTrue;
      check(a == b).isFalse;
      check(a.equalsIgnoringIds(c)).isFalse;
      check(const MathDocument().equalsIgnoringIds(MathDocument())).isTrue;
    });
  });
}
