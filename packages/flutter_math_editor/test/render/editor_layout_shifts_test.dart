import 'dart:ui' show ClipOp, Paragraph;

import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document, forEditing: true));

class _TestCanvas extends Fake implements Canvas {
  final List<RRect> drawnRRects = <RRect>[];
  final List<Paint> rrectPaints = <Paint>[];
  final List<Rect> drawnRects = <Rect>[];
  final List<Paint> rectPaints = <Paint>[];

  @override
  void drawRRect(RRect rrect, Paint paint) {
    drawnRRects.add(rrect);
    rrectPaints.add(
      Paint()
        ..color = paint.color
        ..style = paint.style
        ..strokeWidth = paint.strokeWidth,
    );
  }

  @override
  void drawRect(Rect rect, Paint paint) {
    drawnRects.add(rect);
    rectPaints.add(Paint()..color = paint.color);
  }

  void drawGlyph(int glyphId, Paint paint) {}

  @override
  void drawParagraph(Paragraph paragraph, Offset offset) {}

  @override
  void drawPath(Path path, Paint paint) {}

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void translate(double dx, double dy) {}

  @override
  void clipRect(
    Rect rect, {
    ClipOp clipOp = ClipOp.intersect,
    bool doAntiAlias = true,
  }) {}
}

class _TestPaintingContext extends Fake implements PaintingContext {
  _TestPaintingContext(this.canvas);

  @override
  final Canvas canvas;
}

Future<RenderMathEditableBox> _pump(
  WidgetTester tester,
  MathDocument document, {
  double fontSize = 24.0,
  double devicePixelRatio = 1.0,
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
          devicePixelRatio: devicePixelRatio,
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

  group('Task A: Trailing binary operator and caret positioning', () {
    testWidgets('rendered width and caret x for 5^6\\times vs 5^6\\times7', (
      tester,
    ) async {
      final docOp = LatexCodec.decode(r'5^6\times');
      final docFull = LatexCodec.decode(r'5^6\times7');
      final boxOp = await _pump(tester, docOp, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      final caretAtEnd = boxOp.hitMap.caretRect(
        MathPosition(offset: docOp.root.length),
      );
      final atom7 = docFull.root.children.whereType<SymbolNode>().last;
      final hit7 = boxFull.hitMap.hitBoxes.firstWhere(
        (h) => h.ref == SourceRef.atom(atom7.id),
      );

      // Caret x at slot end sits where the next operand starts.
      check(caretAtEnd.left).isCloseTo(hit7.rect.left, 0.05);

      // Box width of 5^6\times equals 5^6\times7 minus width of 7.
      check(boxOp.size.width)
          .isCloseTo(boxFull.size.width - hit7.rect.width, 0.05);
    });

    testWidgets('rendered width and caret x for 5- vs 5-7', (tester) async {
      final docOp = LatexCodec.decode(r'5-');
      final docFull = LatexCodec.decode(r'5-7');
      final boxOp = await _pump(tester, docOp, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      final caretAtEnd = boxOp.hitMap.caretRect(
        MathPosition(offset: docOp.root.length),
      );
      final atom7 = docFull.root.children.whereType<SymbolNode>().last;
      final hit7 = boxFull.hitMap.hitBoxes.firstWhere(
        (h) => h.ref == SourceRef.atom(atom7.id),
      );

      check(caretAtEnd.left).isCloseTo(hit7.rect.left, 0.05);
      check(boxOp.size.width)
          .isCloseTo(boxFull.size.width - hit7.rect.width, 0.05);
    });

    testWidgets('rendered width and caret x for 5+ vs 5+7', (tester) async {
      final docOp = LatexCodec.decode(r'5+');
      final docFull = LatexCodec.decode(r'5+7');
      final boxOp = await _pump(tester, docOp, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      final caretAtEnd = boxOp.hitMap.caretRect(
        MathPosition(offset: docOp.root.length),
      );
      final atom7 = docFull.root.children.whereType<SymbolNode>().last;
      final hit7 = boxFull.hitMap.hitBoxes.firstWhere(
        (h) => h.ref == SourceRef.atom(atom7.id),
      );

      check(caretAtEnd.left).isCloseTo(hit7.rect.left, 0.05);
      check(boxOp.size.width)
          .isCloseTo(boxFull.size.width - hit7.rect.width, 0.05);
    });

    testWidgets('rendered width and caret x inside fraction numerator', (
      tester,
    ) async {
      final docOp = LatexCodec.decode(r'\frac{5\times}{2}');
      final docFull = LatexCodec.decode(r'\frac{5\times7}{2}');
      final boxOp = await _pump(tester, docOp, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      final fracOp = docOp.root.children.whereType<FractionNode>().single;
      final caretAtNumEnd = boxOp.hitMap.caretRect(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fracOp.id, 0)],
          offset: fracOp.numerator.length,
        ),
      );

      final fracFull = docFull.root.children.whereType<FractionNode>().single;
      final atom7 = fracFull.numerator.children.whereType<SymbolNode>().last;
      final hit7 = boxFull.hitMap.hitBoxes.firstWhere(
        (h) => h.ref == SourceRef.atom(atom7.id),
      );

      check(caretAtNumEnd.left).isCloseTo(hit7.rect.left, 0.05);
    });

    testWidgets('rendered width and caret x inside script', (tester) async {
      final docOp = LatexCodec.decode(r'x^{5\times}');
      final docFull = LatexCodec.decode(r'x^{5\times7}');
      final boxOp = await _pump(tester, docOp, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      final scriptOp = docOp.root.children.whereType<ScriptNode>().single;
      final caretAtScriptEnd = boxOp.hitMap.caretRect(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(scriptOp.id, 0)],
          offset: scriptOp.superscript!.length,
        ),
      );

      final scriptFull = docFull.root.children.whereType<ScriptNode>().single;
      final atom7 = scriptFull.superscript!.children
          .whereType<SymbolNode>()
          .last;
      final hit7 = boxFull.hitMap.hitBoxes.firstWhere(
        (h) => h.ref == SourceRef.atom(atom7.id),
      );

      check(caretAtScriptEnd.left).isCloseTo(hit7.rect.left, 0.05);
    });
  });

  group('Task B: Empty vs one-digit slot total dimensions in editor', () {
    testWidgets('empty fraction denominator vs one-digit denominator', (
      tester,
    ) async {
      final docEmpty = LatexCodec.decode(r'\frac{6}{}');
      final docFull = LatexCodec.decode(r'\frac{6}{7}');
      final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      check(boxEmpty.size.width).isCloseTo(boxFull.size.width, 0.05);
      check(boxEmpty.size.height).isCloseTo(boxFull.size.height, 0.05);
    });

    testWidgets('empty sqrt radicand vs one-digit radicand', (tester) async {
      final docEmpty = LatexCodec.decode(r'\sqrt{}');
      final docFull = LatexCodec.decode(r'\sqrt{7}');
      final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      check(boxEmpty.size.width).isCloseTo(boxFull.size.width, 0.05);
    });

    testWidgets('empty matrix cell vs one-digit cell', (tester) async {
      final docEmpty = LatexCodec.decode(r'\begin{matrix}&\\&\end{matrix}');
      final docFull = LatexCodec.decode(r'\begin{matrix}0&0\\0&0\end{matrix}');
      final boxEmpty = await _pump(tester, docEmpty, fontSize: fontSize);
      final boxFull = await _pump(tester, docFull, fontSize: fontSize);

      check(boxEmpty.size.width).isCloseTo(boxFull.size.width, 0.05);
    });
  });

  group('Task C: Root empty-field placeholder', () {
    testWidgets('keeps rect for hit testing and caret but does not paint box', (
      tester,
    ) async {
      final docEmpty = const MathDocument();
      final box = await _pump(tester, docEmpty, fontSize: fontSize);

      // Rect is kept in placeholderRects and hitBoxes.
      final rootRect = box.hitMap.placeholderRect(SourceRef.root);
      check(rootRect).isNotNull;
      check(rootRect!.width).isGreaterThan(0);

      // Hit testing works on the empty root field.
      final hit = box.hitMap.hitTest(rootRect.center);
      check(hit).isNotNull;
      check(hit!.ref).equals(SourceRef.root);

      // Painting the empty root field draws NO RRect box.
      final testCanvas = _TestCanvas();
      final context = _TestPaintingContext(testCanvas);
      box.paint(context, Offset.zero);
      check(testCanvas.drawnRRects).isEmpty;
    });

    testWidgets('non-root empty slot DOES paint placeholder box', (
      tester,
    ) async {
      final doc = LatexCodec.decode(r'\frac{a}{}');
      final box = await _pump(tester, doc, fontSize: fontSize);

      final testCanvas = _TestCanvas();
      final context = _TestPaintingContext(testCanvas);
      box.paint(context, Offset.zero);

      // Non-root empty slot has drawn RRects (fill and stroke).
      check(testCanvas.drawnRRects.length).equals(2);
    });
  });

  group('Task E: Caret inside empty slot, active styling, pixel snapping', () {
    testWidgets(
      'caret inside empty slot is inset by border width and does not straddle outline',
      (tester) async {
        final doc = LatexCodec.decode(r'\frac{a}{}');
        final box = await _pump(
          tester,
          doc,
          fontSize: fontSize,
          devicePixelRatio: 1.0,
        );

        final frac = doc.root.children.whereType<FractionNode>().single;
        final emptyRef = SourceRef.slot(frac.id, 1);
        final emptyBox = box.hitMap.placeholderRect(emptyRef)!;

        // Position caret in the empty denominator.
        box.applyViewState(
          caretPosition: MathPosition(
            slotPath: <SlotSegment>[SlotSegment(frac.id, 1)],
            offset: 0,
          ),
          selection: box.selection,
          errorNodeIds: box.errorNodeIds,
        );

        final testCanvas = _TestCanvas();
        final context = _TestPaintingContext(testCanvas);
        box.paint(context, Offset.zero);

        // Caret rect is painted inside the box inset by border width (pixel-snapped).
        const borderWidth = 1.0;
        final caretRect = testCanvas.drawnRects.last;
        final expectedLeft =
            ((emptyBox.left + borderWidth) * 1.0).round() / 1.0;
        final expectedTop = ((emptyBox.top + borderWidth) * 1.0).round() / 1.0;
        final expectedHeight =
            (((emptyBox.height - 2 * borderWidth).clamp(0.0, double.infinity)) *
                    1.0)
                .round() /
            1.0;
        check(caretRect.left).equals(expectedLeft);
        check(caretRect.top).equals(expectedTop);
        check(caretRect.height).equals(expectedHeight);
      },
    );

    testWidgets(
      'active empty slot gets primary tint + outline without changing box size',
      (tester) async {
        final doc = LatexCodec.decode(r'\frac{a}{}');
        final box = await _pump(tester, doc, fontSize: fontSize);

        final frac = doc.root.children.whereType<FractionNode>().single;
        final emptyRef = SourceRef.slot(frac.id, 1);
        final emptyBox = box.hitMap.placeholderRect(emptyRef)!;

        // 1. Inactive state (no caret in empty slot).
        box.applyViewState(
          caretPosition: MathPosition(offset: 0), // Root slot offset 0
          selection: box.selection,
          errorNodeIds: box.errorNodeIds,
        );
        final canvasInactive = _TestCanvas();
        box.paint(_TestPaintingContext(canvasInactive), Offset.zero);

        final inactiveRRect = canvasInactive.drawnRRects.first;
        final inactiveFill = canvasInactive.rrectPaints[0];
        final inactiveStroke = canvasInactive.rrectPaints[1];

        const defaultStyle = MathRenderStyle();
        check(inactiveFill.color.toARGB32())
            .equals(defaultStyle.placeholderColor.toARGB32());
        check(inactiveStroke.color.toARGB32())
            .equals(defaultStyle.placeholderBorderColor.toARGB32());

        // 2. Active state (caret in empty denominator).
        box.applyViewState(
          caretPosition: MathPosition(
            slotPath: <SlotSegment>[SlotSegment(frac.id, 1)],
            offset: 0,
          ),
          selection: box.selection,
          errorNodeIds: box.errorNodeIds,
        );
        final canvasActive = _TestCanvas();
        box.paint(_TestPaintingContext(canvasActive), Offset.zero);

        final activeRRect = canvasActive.drawnRRects.first;
        final activeFill = canvasActive.rrectPaints[0];
        final activeStroke = canvasActive.rrectPaints[1];

        // Primary tint and outline.
        check(
          activeFill.color.toARGB32(),
        ).equals(defaultStyle.cursorColor.withValues(alpha: 0.12).toARGB32());
        check(activeStroke.color.toARGB32())
            .equals(defaultStyle.cursorColor.toARGB32());

        // Box size does not change between states.
        check(activeRRect.outerRect).equals(inactiveRRect.outerRect);
        check(activeRRect.outerRect).equals(emptyBox);
        check(activeStroke.strokeWidth).equals(inactiveStroke.strokeWidth);
      },
    );

    testWidgets('caret coordinates are pixel-snapped to device pixels', (
      tester,
    ) async {
      final doc = LatexCodec.decode(r'x+y');
      final box = await _pump(
        tester,
        doc,
        fontSize: fontSize,
        devicePixelRatio: 2.0,
      );

      box.applyViewState(
        caretPosition: MathPosition(offset: 1),
        selection: box.selection,
        errorNodeIds: box.errorNodeIds,
      );
      final testCanvas = _TestCanvas();
      box.paint(_TestPaintingContext(testCanvas), Offset.zero);

      final caretRect = testCanvas.drawnRects.last;
      // At DPR 2.0, coordinates snapped to device pixels are exact multiples of 0.5.
      check((caretRect.left * 2.0).roundToDouble())
          .isCloseTo(caretRect.left * 2.0, 0.001);
      check((caretRect.top * 2.0).roundToDouble())
          .isCloseTo(caretRect.top * 2.0, 0.001);
    });
  });
}
