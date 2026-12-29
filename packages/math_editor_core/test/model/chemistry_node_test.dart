import 'package:checks/checks.dart';
import 'package:math_editor_core/src/model/ast.dart';
import 'package:math_editor_core/src/model/math_document.dart'
    show MathDocument;
import 'package:test/test.dart';

void main() {
  group('EditableSourceNode', () {
    test('raw LaTeX exposes its exact source', () {
      const source = r'\mathbf{x}';
      final raw = RawLatexNode(id: 'raw', latex: source);
      final editable = raw as EditableSourceNode;

      check(editable.editableSource).equals(source);
      check(raw.editableSource).equals(source);
    });

    test('chemistry exposes its exact full command', () {
      const source = r'\ce{H2O}';
      final chemistry = ChemistryNode(id: 'chem', latex: source);
      final editable = chemistry as EditableSourceNode;

      check(editable.editableSource).equals(source);
      check(chemistry.editableSource).equals(source);
    });
  });

  group('ChemistryNode', () {
    test('is a source-atomic leaf', () {
      final node = ChemistryNode(id: 'chem', latex: r'\ce{H2O}');

      check(node).isA<MathNode>();
      check(node).isA<EditableSourceNode>();
      check(node).isNotA<RawLatexNode>();
      check(node.slots).isEmpty;
      check(() => node.slots.add(MathSlot.empty)).throws<UnsupportedError>();
      check(() => node.withSlot(0, MathSlot.empty)).throws<RangeError>();
      check(() => node.withSlot(-1, MathSlot.empty)).throws<RangeError>();
    });

    test('structural equality and hashCode include id and exact source', () {
      final node = ChemistryNode(id: 'chem', latex: r'\ce{H2O}');
      final same = ChemistryNode(id: 'chem', latex: r'\ce{H2O}');
      final otherId = ChemistryNode(id: 'other', latex: r'\ce{H2O}');
      final otherSource = ChemistryNode(id: 'chem', latex: r'\ce{ H2O }');

      check(node).equals(same);
      check(node.hashCode).equals(same.hashCode);
      check(node == otherId).isFalse;
      check(node == otherSource).isFalse;
    });

    test('equalsIgnoringIds ignores only the id', () {
      final node = ChemistryNode(id: 'chem', latex: r'\ce{H2O}');
      final otherId = ChemistryNode(id: 'other', latex: r'\ce{H2O}');
      final otherSource = ChemistryNode(id: 'other', latex: r'\ce{H2O2}');

      check(node.equalsIgnoringIds(otherId)).isTrue;
      check(node.equalsIgnoringIds(otherSource)).isFalse;
      check(node.equalsIgnoringIds(node)).isTrue;
    });

    test('raw and chemistry atoms remain distinct in both equality orders', () {
      final raw = RawLatexNode(id: 'same', latex: r'\ce{H2O}');
      final chemistry = ChemistryNode(id: 'same', latex: r'\ce{H2O}');

      check(raw == chemistry).isFalse;
      check(chemistry == raw).isFalse;
      check(raw.equalsIgnoringIds(chemistry)).isFalse;
      check(chemistry.equalsIgnoringIds(raw)).isFalse;
    });

    test('participates in document structural equality', () {
      final first = MathDocument(
        root: MathSlot([ChemistryNode(id: 'a', latex: r'\ce{H2O}')]),
      );
      final second = MathDocument(
        root: MathSlot([ChemistryNode(id: 'b', latex: r'\ce{H2O}')]),
      );

      check(first == second).isFalse;
      check(first.equalsIgnoringIds(second)).isTrue;
    });
  });
}
