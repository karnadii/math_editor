import 'package:checks/checks.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:test/test.dart';

void main() {
  group('Task A: Trailing binary operator shift', () {
    test(
      'rendered width of 5^6\\times equals 5^6\\times7 minus width of 7',
      () {
        final docOp = LatexCodec.decode(r'5^6\times');
        final docOperand = LatexCodec.decode(r'5^6\times7');
        final doc7 = LatexCodec.decode('7');

        final boxOp = renderNodesToBox(
          KatexLowering.lower(docOp, forEditing: true),
        );
        final boxOperand = renderNodesToBox(
          KatexLowering.lower(docOperand, forEditing: true),
        );
        final box7 = renderNodesToBox(
          KatexLowering.lower(doc7, forEditing: true),
        );

        check(boxOp.width).isCloseTo(boxOperand.width - box7.width, 1e-4);
      },
    );

    test('rendered width of 5- equals 5-7 minus width of 7', () {
      final docOp = LatexCodec.decode('5-');
      final docOperand = LatexCodec.decode('5-7');
      final doc7 = LatexCodec.decode('7');

      final boxOp = renderNodesToBox(
        KatexLowering.lower(docOp, forEditing: true),
      );
      final boxOperand = renderNodesToBox(
        KatexLowering.lower(docOperand, forEditing: true),
      );
      final box7 = renderNodesToBox(
        KatexLowering.lower(doc7, forEditing: true),
      );

      check(boxOp.width).isCloseTo(boxOperand.width - box7.width, 1e-4);
    });

    test('rendered width of 5+ equals 5+7 minus width of 7', () {
      final docOp = LatexCodec.decode('5+');
      final docOperand = LatexCodec.decode('5+7');
      final doc7 = LatexCodec.decode('7');

      final boxOp = renderNodesToBox(
        KatexLowering.lower(docOp, forEditing: true),
      );
      final boxOperand = renderNodesToBox(
        KatexLowering.lower(docOperand, forEditing: true),
      );
      final box7 = renderNodesToBox(
        KatexLowering.lower(doc7, forEditing: true),
      );

      check(boxOp.width).isCloseTo(boxOperand.width - box7.width, 1e-4);
    });

    test('trailing binary operator inside fraction numerator', () {
      final docOp = LatexCodec.decode(r'\frac{5+}{2}');
      final docOperand = LatexCodec.decode(r'\frac{5+7}{2}');

      // In \frac{5+}{2}, numerator slot is 5+. When 7 is added, numerator becomes 5+7.
      // Since forEditing: true gives 5+ the full binary spacing after +,
      // the numerator width of \frac{5+}{2} + width of 7 equals numerator width of \frac{5+7}{2}.
      final numOp = renderNodesToBox(
        KatexLowering.lower(
          MathDocument(
            root: (docOp.root.children.first as FractionNode).numerator,
          ),
          forEditing: true,
        ),
      );
      final numOperand = renderNodesToBox(
        KatexLowering.lower(
          MathDocument(
            root: (docOperand.root.children.first as FractionNode).numerator,
          ),
          forEditing: true,
        ),
      );
      final box7 = renderNodesToBox(
        KatexLowering.lower(LatexCodec.decode('7'), forEditing: true),
      );

      check(numOp.width).isCloseTo(numOperand.width - box7.width, 1e-4);
    });

    test('trailing binary operator inside a script', () {
      final docOp = LatexCodec.decode(r'x^{5+}');
      final docOperand = LatexCodec.decode(r'x^{5+7}');
      final boxOp = renderNodesToBox(
        KatexLowering.lower(docOp, forEditing: true),
      );
      final boxOperand = renderNodesToBox(
        KatexLowering.lower(docOperand, forEditing: true),
      );

      // In script style (scale 0.7), the digit 7 is 0.5 * 0.7 = 0.35em wide.
      // Since tight spacing around binary operators is 0 in script style,
      // appending 7 increases the width by exactly the width of the digit 7 (0.35em).
      const scriptDigitWidth = 0.5 * 0.7;
      check(boxOp.width).isCloseTo(boxOperand.width - scriptDigitWidth, 1e-4);
    });

    test('leading binary operator (unary minus) is left as is', () {
      final docUnary = LatexCodec.decode('-');
      final boxDefault = renderNodesToBox(KatexLowering.lower(docUnary));
      final boxEditing = renderNodesToBox(
        KatexLowering.lower(docUnary, forEditing: true),
      );

      // With forEditing: true, a bare unary minus must have identical dimensions to default.
      check(boxEditing.width).equals(boxDefault.width);
    });

    test('forEditing false leaves lowered dimensions identical to default', () {
      final doc = LatexCodec.decode(r'5^6\times');
      final boxDefault = renderNodesToBox(KatexLowering.lower(doc));
      final boxExplicitFalse = renderNodesToBox(
        KatexLowering.lower(doc, forEditing: false),
      );

      check(boxExplicitFalse.width).equals(boxDefault.width);
    });
  });

  group('Task B: Empty slot placeholder dimensions', () {
    test(
      'empty vs one-digit fraction denominator matches in width and height',
      () {
        final docEmpty = LatexCodec.decode(r'\frac{6}{}');
        final docFilled = LatexCodec.decode(r'\frac{6}{7}');

        final boxEmpty = renderNodesToBox(KatexLowering.lower(docEmpty));
        final boxFilled = renderNodesToBox(KatexLowering.lower(docFilled));

        check(boxEmpty.width).isCloseTo(boxFilled.width, 1e-4);
        check(boxEmpty.height).isCloseTo(boxFilled.height, 1e-4);
        check(boxEmpty.depth).isCloseTo(boxFilled.depth, 1e-4);
      },
    );

    test(
      'fraction in textstyle and displaystyle has equal empty vs one-digit width',
      () {
        final docTextEmpty = LatexCodec.decode(r'\textstyle \frac{6}{}');
        final docTextFilled = LatexCodec.decode(r'\textstyle \frac{6}{7}');
        final boxTextEmpty = renderNodesToBox(
          KatexLowering.lower(docTextEmpty),
        );
        final boxTextFilled = renderNodesToBox(
          KatexLowering.lower(docTextFilled),
        );
        check(boxTextEmpty.width).isCloseTo(boxTextFilled.width, 1e-4);

        final docDispEmpty = LatexCodec.decode(r'\displaystyle \frac{6}{}');
        final docDispFilled = LatexCodec.decode(r'\displaystyle \frac{6}{7}');
        final boxDispEmpty = renderNodesToBox(
          KatexLowering.lower(docDispEmpty),
        );
        final boxDispFilled = renderNodesToBox(
          KatexLowering.lower(docDispFilled),
        );
        check(boxDispEmpty.width).isCloseTo(boxDispFilled.width, 1e-4);
      },
    );

    test('fraction inside script has equal empty vs one-digit width', () {
      final docEmpty = LatexCodec.decode(r'x^{\frac{6}{}}');
      final docFilled = LatexCodec.decode(r'x^{\frac{6}{7}}');

      final boxEmpty = renderNodesToBox(KatexLowering.lower(docEmpty));
      final boxFilled = renderNodesToBox(KatexLowering.lower(docFilled));

      check(boxEmpty.width).isCloseTo(boxFilled.width, 1e-4);
    });

    test('sqrt empty vs one-digit radicand matches in width', () {
      final docEmpty = LatexCodec.decode(r'\sqrt{}');
      final docFilled = LatexCodec.decode(r'\sqrt{0}');

      final boxEmpty = renderNodesToBox(KatexLowering.lower(docEmpty));
      final boxFilled = renderNodesToBox(KatexLowering.lower(docFilled));

      check(boxEmpty.width).isCloseTo(boxFilled.width, 1e-4);
    });

    test('matrix cell empty vs one-digit matches in width', () {
      final docEmpty = LatexCodec.decode(r'\begin{matrix}&b\\c&d\end{matrix}');
      final docFilled = LatexCodec.decode(
        r'\begin{matrix}0&b\\c&d\end{matrix}',
      );

      final boxEmpty = renderNodesToBox(KatexLowering.lower(docEmpty));
      final boxFilled = renderNodesToBox(KatexLowering.lower(docFilled));

      check(boxEmpty.width).isCloseTo(boxFilled.width, 1e-4);
    });

    test('big-operator limits empty vs one-digit match in width', () {
      final docEmpty = LatexCodec.decode(r'\sum_{}^{} x');
      final docFilled = LatexCodec.decode(r'\sum_{0}^{0} x');

      final boxEmpty = renderNodesToBox(KatexLowering.lower(docEmpty));
      final boxFilled = renderNodesToBox(KatexLowering.lower(docFilled));

      check(boxEmpty.width).isCloseTo(boxFilled.width, 1e-4);
    });
  });
}
