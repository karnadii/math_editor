/// Caret context announcements.
///
/// The caret announcement names its container and then the caret's context
/// inside it: a start/end boundary phrase at the slot edges, or the token that
/// follows the caret. These tests cover fraction, script, radical, matrix and
/// text slots both directly and through a real `MathField`'s semantics.
library;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:math_editor_core/math_editor_core.dart';

/// The first child of type [T] in the document's root slot.
T firstNode<T extends MathNode>(MathDocument document) =>
    document.root.children.whereType<T>().first;

/// A caret at [offset] of slot [slotIndex] on the node [nodeId].
MathPosition inSlot(String nodeId, int slotIndex, {int offset = 0}) =>
    MathPosition(
      slotPath: <SlotSegment>[SlotSegment(nodeId, slotIndex)],
      offset: offset,
    );

void main() {
  const spoken = SpokenMath();

  group('caret context in a fraction', () {
    test('numerator start, token and end', () {
      final document = LatexCodec.decode(r'\frac{ab}{c}');
      final fraction = firstNode<FractionNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(fraction.id, 0, offset: 0)),
      ).equals('in numerator, start of container');
      check(
        spoken.caretAnnouncement(document, inSlot(fraction.id, 0, offset: 1)),
      ).equals('in numerator, before b');
      check(
        spoken.caretAnnouncement(document, inSlot(fraction.id, 0, offset: 2)),
      ).equals('in numerator, end of container');
    });

    test('denominator start', () {
      final document = LatexCodec.decode(r'\frac{ab}{c}');
      final fraction = firstNode<FractionNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(fraction.id, 1, offset: 0)),
      ).equals('in denominator, start of container');
    });
  });

  group('caret context in a script', () {
    test('exponent start, token and end', () {
      final document = LatexCodec.decode('x^{ab}');
      final script = firstNode<ScriptNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(script.id, 0, offset: 0)))
          .equals('in exponent, start of container');
      check(spoken.caretAnnouncement(document, inSlot(script.id, 0, offset: 1)))
          .equals('in exponent, before b');
      check(spoken.caretAnnouncement(document, inSlot(script.id, 0, offset: 2)))
          .equals('in exponent, end of container');
    });

    test('subscript start', () {
      final document = LatexCodec.decode('x_{ab}');
      final script = firstNode<ScriptNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(script.id, 0, offset: 0)))
          .equals('in subscript, start of container');
    });
  });

  group('caret context in a radical', () {
    test('radicand token', () {
      final document = LatexCodec.decode(r'\sqrt{ab}');
      final radical = firstNode<RadicalNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(radical.id, 0, offset: 1)),
      ).equals('in radicand, before b');
    });

    test('root index start', () {
      final document = LatexCodec.decode(r'\sqrt[3]{ab}');
      final radical = firstNode<RadicalNode>(document);
      check(
        spoken.caretAnnouncement(document, inSlot(radical.id, 0, offset: 0)),
      ).equals('in root index, start of container');
      check(
        spoken.caretAnnouncement(document, inSlot(radical.id, 1, offset: 1)),
      ).equals('in radicand, before b');
    });
  });

  group('caret context in a matrix', () {
    test('cell start, token and end', () {
      final document = LatexCodec.decode(
        r'\begin{pmatrix}ab&c\\d&e\end{pmatrix}',
      );
      final matrix = firstNode<MatrixNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(matrix.id, 0, offset: 0)))
          .equals('in matrix cell, start of container');
      check(spoken.caretAnnouncement(document, inSlot(matrix.id, 0, offset: 1)))
          .equals('in matrix cell, before b');
      check(spoken.caretAnnouncement(document, inSlot(matrix.id, 0, offset: 2)))
          .equals('in matrix cell, end of container');
    });
  });

  group('caret context in text', () {
    test('text start, token and end', () {
      final document = LatexCodec.decode(r'\text{ab}');
      final text = firstNode<TextNode>(document);
      check(spoken.caretAnnouncement(document, inSlot(text.id, 0, offset: 0)))
          .equals('in text, start of container');
      check(spoken.caretAnnouncement(document, inSlot(text.id, 0, offset: 1)))
          .equals('in text, before b');
      check(spoken.caretAnnouncement(document, inSlot(text.id, 0, offset: 2)))
          .equals('in text, end of container');
    });
  });

  test('a stale caret offset clamps to the end of its slot', () {
    final document = LatexCodec.decode(r'\frac{ab}{c}');
    final fraction = firstNode<FractionNode>(document);
    check(
      spoken.caretAnnouncement(document, inSlot(fraction.id, 0, offset: 99)),
    ).equals('in numerator, end of container');
  });

  group('caret context reaches MathField semantics', () {
    final cases = <(String, String)>[
      (r'\frac{ab}{c}', 'in numerator'),
      ('x^{ab}', 'in exponent'),
      (r'\sqrt{ab}', 'in radicand'),
      (r'\begin{pmatrix}ab&c\\d&e\end{pmatrix}', 'in matrix cell'),
      (r'\text{ab}', 'in text'),
    ];

    for (final entry in cases) {
      testWidgets('${entry.$1} announces its token context', (tester) async {
        final handle = tester.ensureSemantics();
        final controller = MathEditingController(initialLatex: entry.$1);
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MathField(
                controller: controller,
                keyboardType: MathKeyboardType.system,
              ),
            ),
          ),
        );
        await tester.tap(find.byType(RenderMathEditable));
        await tester.pump();

        final owner = controller.document.root.children.last;
        controller.selection = MathSelection.collapsed(
          inSlot(owner.id, 0, offset: 1),
        );
        await tester.pump();

        final data = tester
            .getSemantics(find.byType(RenderMathEditable))
            .getSemanticsData();
        check(data.value).equals('${entry.$2}, before b');
        handle.dispose();
      });
    }
  });
}
