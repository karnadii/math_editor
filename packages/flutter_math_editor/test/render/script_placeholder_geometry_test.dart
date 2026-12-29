import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document));

Future<RenderMathEditableBox> _pump(
  WidgetTester tester,
  MathDocument document, {
  double fontSize = 24.0,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RenderMathEditable(
          key: UniqueKey(),
          root: _render(document),
          document: document,
          style: MathRenderStyle(fontSize: fontSize),
        ),
      ),
    ),
  );
  return tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
}

void main() {
  const fontSize = 24.0;

  group('empty script placeholder geometry and caret alignment', () {
    testWidgets(
      '5_{} empty subscript placeholder matches filled 5_5 digit rect',
      (tester) async {
        final docEmpty = LatexCodec.decode(r'5_{}');
        final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
        final baseEmpty5 = docEmpty.root.children.whereType<SymbolNode>().first;
        final scriptEmpty = docEmpty.root.children
            .whereType<ScriptNode>()
            .single;
        final emptyRef = SourceRef.slot(scriptEmpty.id, 0);
        final emptyRect = boxEmpty.hitMap.placeholderRect(emptyRef);
        check(emptyRect).isNotNull;

        final emptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == emptyRef,
        );
        final baseEmptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseEmpty5.id),
        );

        final docFilled = LatexCodec.decode(r'5_5');
        final boxFilled = await _pump(tester, docFilled, fontSize: fontSize);
        final baseFilled5 = docFilled.root.children
            .whereType<SymbolNode>()
            .first;
        final scriptFilled = docFilled.root.children
            .whereType<ScriptNode>()
            .single;
        final filled5 = scriptFilled.subscript!.children.first;
        final filledHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(filled5.id),
        );
        final baseFilledHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseFilled5.id),
        );

        // Empty rect sits on its script baseline.
        check(emptyRect!.bottom).isCloseTo(emptyHit.baselineY, 0.1);

        // Relative to the base digit baseline, script baseline shift matches filled.
        final emptyShift = emptyRect.bottom - baseEmptyHit.baselineY;
        final filledShift = filledHit.baselineY - baseFilledHit.baselineY;
        check(emptyShift).isCloseTo(filledShift, 0.5);

        // Left edge, baseline, and height match within small tolerance.
        check(emptyRect.left).isCloseTo(filledHit.rect.left, 1.5);
        check(emptyRect.height).isCloseTo(filledHit.rect.height, 2.5);

        // Caret in empty subscript slot is aligned with placeholder on the baseline.
        final caretPos = MathPosition(
          slotPath: [SlotSegment(scriptEmpty.id, 0)],
          offset: 0,
        );
        final caretRect = boxEmpty.hitMap.caretRect(caretPos);
        check(caretRect.left).isCloseTo(emptyRect.left, 0.1);
        check(caretRect.bottom).isCloseTo(emptyRect.bottom, 0.1);
        check(caretRect.height).isCloseTo(emptyRect.height, 0.1);
      },
    );

    testWidgets(
      '5^{} empty superscript placeholder matches filled 5^5 digit rect',
      (tester) async {
        final docEmpty = LatexCodec.decode(r'5^{}');
        final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
        final baseEmpty5 = docEmpty.root.children.whereType<SymbolNode>().first;
        final scriptEmpty = docEmpty.root.children
            .whereType<ScriptNode>()
            .single;
        final emptyRef = SourceRef.slot(scriptEmpty.id, 0);
        final emptyRect = boxEmpty.hitMap.placeholderRect(emptyRef);
        check(emptyRect).isNotNull;

        final emptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == emptyRef,
        );
        final baseEmptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseEmpty5.id),
        );

        final docFilled = LatexCodec.decode(r'5^5');
        final boxFilled = await _pump(tester, docFilled, fontSize: fontSize);
        final baseFilled5 = docFilled.root.children
            .whereType<SymbolNode>()
            .first;
        final scriptFilled = docFilled.root.children
            .whereType<ScriptNode>()
            .single;
        final filled5 = scriptFilled.superscript!.children.first;
        final filledHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(filled5.id),
        );
        final baseFilledHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseFilled5.id),
        );

        // Empty rect sits on its script baseline.
        check(emptyRect!.bottom).isCloseTo(emptyHit.baselineY, 0.1);

        // Relative to the base digit baseline, script baseline shift matches filled.
        final emptyShift = emptyRect.bottom - baseEmptyHit.baselineY;
        final filledShift = filledHit.baselineY - baseFilledHit.baselineY;
        check(emptyShift).isCloseTo(filledShift, 0.5);

        // Left edge, baseline, and height match within small tolerance.
        check(emptyRect.left).isCloseTo(filledHit.rect.left, 1.5);
        check(emptyRect.height).isCloseTo(filledHit.rect.height, 2.5);

        // Caret in empty superscript slot is aligned on the script baseline.
        final caretPos = MathPosition(
          slotPath: [SlotSegment(scriptEmpty.id, 0)],
          offset: 0,
        );
        final caretRect = boxEmpty.hitMap.caretRect(caretPos);
        check(caretRect.left).isCloseTo(emptyRect.left, 0.1);
        check(caretRect.bottom).isCloseTo(emptyRect.bottom, 0.1);
        check(caretRect.height).isCloseTo(emptyRect.height, 0.1);
      },
    );

    testWidgets(
      '5^{} and 5_{} have distinct vertical positions (sup strictly above sub)',
      (tester) async {
        // Test both individual expressions and combined 5_{}^{}.
        final docSup = LatexCodec.decode(r'5^{}');
        final boxSup = await _pump(tester, docSup, fontSize: fontSize);
        final baseSup = docSup.root.children.whereType<SymbolNode>().first;
        final scriptSup = docSup.root.children.whereType<ScriptNode>().single;
        final supRect = boxSup.hitMap.placeholderRect(
          SourceRef.slot(scriptSup.id, 0),
        )!;
        final baseSupHit = boxSup.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseSup.id),
        );

        final docSub = LatexCodec.decode(r'5_{}');
        final boxSub = await _pump(tester, docSub, fontSize: fontSize);
        final baseSub = docSub.root.children.whereType<SymbolNode>().first;
        final scriptSub = docSub.root.children.whereType<ScriptNode>().single;
        final subRect = boxSub.hitMap.placeholderRect(
          SourceRef.slot(scriptSub.id, 0),
        )!;
        final baseSubHit = boxSub.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(baseSub.id),
        );

        // Relative to base atom baseline, superscript is strictly above subscript.
        final supRelBottom = supRect.bottom - baseSupHit.baselineY;
        final subRelTop = subRect.top - baseSubHit.baselineY;
        check(supRelBottom).isLessThan(subRelTop);

        // Combined 5_{}^{}: in same coordinate space, sup is strictly above sub.
        final docBoth = LatexCodec.decode(r'5_{}^{}');
        final boxBoth = await _pump(tester, docBoth, fontSize: fontSize);
        final scriptBoth = docBoth.root.children.whereType<ScriptNode>().single;
        final bothSupRect = boxBoth.hitMap.placeholderRect(
          SourceRef.slot(scriptBoth.id, 0),
        )!;
        final bothSubRect = boxBoth.hitMap.placeholderRect(
          SourceRef.slot(scriptBoth.id, 1),
        )!;
        check(bothSupRect.bottom).isLessThan(bothSubRect.top);
      },
    );

    testWidgets(
      r'\int_{}^{} empty limits match filled \int_5^5 limit rects and positions',
      (tester) async {
        final docEmpty = LatexCodec.decode(r'\int_{}^{}');
        final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
        final bigOpEmpty = docEmpty.root.children.whereType<BigOpNode>().single;
        final lowerEmptyRef = SourceRef.slot(bigOpEmpty.id, 0);
        final upperEmptyRef = SourceRef.slot(bigOpEmpty.id, 1);
        final lowerEmptyRect = boxEmpty.hitMap.placeholderRect(lowerEmptyRef);
        final upperEmptyRect = boxEmpty.hitMap.placeholderRect(upperEmptyRef);
        check(lowerEmptyRect).isNotNull;
        check(upperEmptyRect).isNotNull;

        final lowerEmptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == lowerEmptyRef,
        );
        final upperEmptyHit = boxEmpty.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == upperEmptyRef,
        );

        // Both empty rects sit on their respective limit baselines.
        check(lowerEmptyRect!.bottom).isCloseTo(lowerEmptyHit.baselineY, 0.1);
        check(upperEmptyRect!.bottom).isCloseTo(upperEmptyHit.baselineY, 0.1);

        // In the same integral, upper limit is strictly above lower limit.
        check(upperEmptyRect.bottom).isLessThan(lowerEmptyRect.top);

        final docFilled = LatexCodec.decode(r'\int_5^5');
        final boxFilled = await _pump(tester, docFilled, fontSize: fontSize);
        final bigOpFilled = docFilled.root.children
            .whereType<BigOpNode>()
            .single;
        final filledLower5 = bigOpFilled.lower!.children.first;
        final filledUpper5 = bigOpFilled.upper!.children.first;
        final filledLowerHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(filledLower5.id),
        );
        final filledUpperHit = boxFilled.hitMap.hitBoxes.firstWhere(
          (h) => h.ref == SourceRef.atom(filledUpper5.id),
        );

        // Relative limit shifts match filled limits.
        final emptyBaseline = boxEmpty.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        )!;
        final filledBaseline = boxFilled.computeDistanceToActualBaseline(
          TextBaseline.alphabetic,
        )!;
        final emptyLowerShift = lowerEmptyRect.bottom - emptyBaseline;
        final filledLowerShift = filledLowerHit.baselineY - filledBaseline;
        check(emptyLowerShift).isCloseTo(filledLowerShift, 0.5);

        final emptyUpperShift = upperEmptyRect.bottom - emptyBaseline;
        final filledUpperShift = filledUpperHit.baselineY - filledBaseline;
        check(emptyUpperShift).isCloseTo(filledUpperShift, 0.5);

        // Geometry size and alignment match within tolerance.
        check(lowerEmptyRect.left).isCloseTo(filledLowerHit.rect.left, 2.0);
        check(lowerEmptyRect.height).isCloseTo(filledLowerHit.rect.height, 2.5);

        check(upperEmptyRect.left).isCloseTo(filledUpperHit.rect.left, 2.0);
        check(upperEmptyRect.height).isCloseTo(filledUpperHit.rect.height, 2.5);
      },
    );

    testWidgets('non-zero boxes (fraction, radical) retain valid geometry', (
      tester,
    ) async {
      final docFrac = LatexCodec.decode(r'\frac{}{}');
      final boxFrac = await _pump(tester, docFrac, fontSize: fontSize);
      final frac = docFrac.root.children.whereType<FractionNode>().single;
      final numRect = boxFrac.hitMap.placeholderRect(
        SourceRef.slot(frac.id, 0),
      );
      final denomRect = boxFrac.hitMap.placeholderRect(
        SourceRef.slot(frac.id, 1),
      );
      check(numRect).isNotNull;
      check(denomRect).isNotNull;
      check(numRect!.width).isGreaterThan(0);
      check(denomRect!.width).isGreaterThan(0);
      check(numRect.bottom).isLessThan(denomRect.top);

      final docSqrt = LatexCodec.decode(r'\sqrt{}');
      final boxSqrt = await _pump(tester, docSqrt, fontSize: fontSize);
      final radical = docSqrt.root.children.whereType<RadicalNode>().single;
      final radRect = boxSqrt.hitMap.placeholderRect(
        SourceRef.slot(radical.id, 0),
      );
      check(radRect).isNotNull;
      check(radRect!.width).isGreaterThan(0);
      check(radRect.height).isGreaterThan(0);
    });
  });
}
