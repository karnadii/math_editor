/// `insertTemplate` on `MathEditingController`.
///
/// It is deliberately a thin composition over `insertStructure`: the template's
/// built node enters the document with the structure's semantics (construct
/// policy, selection wrapping into the first slot, caret in `slotIndex`, one
/// undo group), never with a bespoke insertion path.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:math_editor_core/math_editor_core.dart';

void main() {
  late MathEditingController controller;

  setUp(() => controller = MathEditingController());
  tearDown(() => controller.dispose());

  final fraction = MathTemplateCatalog.standard.byId('fraction')!;
  final text = MathTemplateCatalog.standard.byId('text')!;
  final pmatrix = MathTemplateCatalog.standard.byId('pmatrix')!;
  final cases = MathTemplateCatalog.standard.byId('cases')!;

  test('inserts the built structure and leaves the caret in its slot', () {
    controller.insertTemplate(fraction);
    check(controller.latex).equals(r'\frac{}{}');

    controller.insertSymbol('1');
    check(
      controller.latex,
      because: 'a collapsed insert enters slot 0 (the numerator)',
    ).equals(r'\frac{1}{}');
  });

  test('honours the template slotIndex for the caret', () {
    final denominator = MathTemplate(
      id: 'test.denominator',
      group: 'Test',
      label: 'Denominator',
      slotIndex: 1,
      previewLatex: r'\frac{\square}{\blacksquare}',
      build: (nodes) => nodes.fraction(),
    );
    controller.insertTemplate(denominator);
    controller.insertSymbol('2');
    check(controller.latex).equals(r'\frac{}{2}');
  });

  test('wraps the selection into the first slot', () {
    controller.latex = 'x';
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );

    controller.insertTemplate(fraction);
    check(
      controller.latex,
      because: 'selected x becomes the numerator',
    ).equals(r'\frac{x}{}');
  });

  test('wrapped selection plus slotIndex puts the caret after it', () {
    final denominator = MathTemplate(
      id: 'test.denominator',
      group: 'Test',
      label: 'Denominator',
      slotIndex: 1,
      previewLatex: r'\frac{\square}{\blacksquare}',
      build: (nodes) => nodes.fraction(),
    );
    controller.latex = 'x';
    controller.selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 1),
    );

    controller.insertTemplate(denominator);
    check(controller.latex).equals(r'\frac{x}{}');
    controller.insertSymbol('2');
    check(controller.latex).equals(r'\frac{x}{2}');
  });

  test('is one undo group', () {
    controller.insertSymbol('x');
    final depth = controller.undoDepth;
    controller.insertTemplate(fraction);
    check(
      controller.undoDepth,
      because: 'a structural insert starts a new undo group',
    ).isGreaterThan(depth);

    controller.undo();
    check(controller.latex).equals('x');
  });

  test('is rejected by the construct policy without changing the document', () {
    controller.constructPolicy = MathConstructPolicy.calculator;
    controller.insertTemplate(text);
    check(controller.latex).equals('');
    check(controller.undoDepth).equals(0);

    controller.insertTemplate(pmatrix);
    check(controller.latex).equals('');

    controller.insertTemplate(cases);
    check(
      controller.latex,
      because: 'calculator keeps piecewise cases',
    ).startsWith(r'\begin{cases}');
  });

  test('inserts at a matrix cell caret through the matrix slots', () {
    controller.insertMatrix('pmatrix');
    final before = controller.latex;
    controller.insertTemplate(fraction);
    check(controller.latex != before).isTrue;
    controller.undo();
    check(controller.latex).equals(before);
  });

  group('a template of several nodes', () {
    MathTemplate template(String id) => MathTemplateCatalog.standard.byId(id)!;

    test('puts the caret between its parentheses', () {
      final controller = MathEditingController()
        ..insertTemplate(template('derivative'))
        ..typeCharacter('x');
      check(controller.latex).equals(r'\frac{d}{dx}\left(x\right)');
    });

    test('wraps the selection and is one undo step', () {
      final controller = MathEditingController(initialLatex: 'ab')
        ..selection = MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: 2),
        );
      check(controller.insertTemplate(template('mean'))).isTrue;
      check(controller.latex).equals(r'\operatorname{mean}\left(ab\right)');
      controller.undo();
      check(controller.latex).equals('ab');
    });

    test('is rejected whole by the construct policy', () {
      final controller = MathEditingController()
        ..constructPolicy = MathConstructPolicy.calculator;
      final labelled = MathTemplate.sequence(
        id: 'labelled',
        group: 'Test',
        label: 'Labelled',
        previewLatex: 'x',
        buildNodes: (nodes) => <MathNode>[nodes.symbol('x'), nodes.text('')],
      );
      check(controller.insertTemplate(labelled)).isFalse;
      check(controller.latex).isEmpty;
    });
  });
}
