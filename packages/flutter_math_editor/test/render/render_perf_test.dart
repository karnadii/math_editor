import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:checks/checks.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/box_painter.dart'
    show MathBoxPainter;
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart'
    show
        BoxNode,
        GlyphNode,
        KatexFont,
        KatexFontFamily,
        KatexFontVariant,
        renderNodesToBox;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart'
    show
        LatexCodec,
        MathDocument,
        SymbolKind,
        MathPosition,
        MathSelection,
        MathSlot,
        SymbolNode;

/// Flat document of `count` atoms with deterministic ids.
MathDocument _document(int count) => MathDocument(
  root: MathSlot([
    for (var i = 0; i < count; i++)
      SymbolNode(id: 'a$i', value: 'x', kind: SymbolKind.variable),
  ]),
);

List<HitBox> _hitBoxes(MathDocument document) => [
  for (var i = 0; i < document.root.children.length; i++)
    HitBox(
      rect: Rect.fromLTWH(i * 10.0, 0, 8, 20),
      ref: SourceRef.atom(document.root.children[i].id),
      position: MathPosition(offset: i),
      baselineY: 20,
    ),
];

/// The pre-fix O(n²) algorithm, kept as an independent oracle.
List<Rect> _slowRects(
  MathSelection selection, {
  required MathDocument document,
  required List<HitBox> hitBoxes,
}) {
  final normalized = selection.normalized(document);
  if (normalized.isCollapsed) return const <Rect>[];
  final order = <MathPosition>[];
  var cursor = MathPosition(offset: 0);
  while (true) {
    order.add(cursor);
    final next = moveRight(document, cursor);
    if (next == cursor) break;
    cursor = next;
  }
  final a = order.indexOf(normalized.base);
  final b = order.indexOf(normalized.extent);
  if (a < 0 || b < 0) return const <Rect>[];
  final start = a < b ? a : b;
  final end = a < b ? b : a;
  final covered = <HitBox>[];
  for (final box in hitBoxes) {
    final i = order.indexOf(box.position);
    final j = order.indexOf(moveRight(document, box.position));
    if (i < 0 || j < 0) continue;
    if (i >= start && j <= end) covered.add(box);
  }
  covered.sort((x, y) => x.rect.left.compareTo(y.rect.left));
  if (covered.isEmpty) return const <Rect>[];
  return [
    Rect.fromLTRB(
      covered.first.rect.left,
      covered.first.rect.top,
      covered.last.rect.right,
      covered.first.rect.bottom,
    ),
  ];
}

/// Times [repeats] fresh hit maps and full-selection computations as one
/// batch. A single pass is too short to measure reliably on a busy machine;
/// batching makes each sample long enough to swamp scheduler and GC jitter.
Duration _batchTime(
  MathDocument document,
  List<HitBox> boxes,
  MathSelection selection, {
  required int repeats,
}) {
  final stopwatch = Stopwatch()..start();
  for (var i = 0; i < repeats; i++) {
    // A fresh hit map per iteration mirrors a fresh layout; the selection is
    // new so no selection-rect memo can be reused.
    final map = LayoutHitMap(
      hitBoxes: boxes,
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: Rect.zero,
      document: document,
    );
    map.selectionRects(selection);
  }
  stopwatch.stop();
  return stopwatch.elapsed;
}

final BoxNode _styleRoot = renderNodesToBox(
  KatexLowering.lower(LatexCodec.decode(r'\frac{a}{b}')),
);

/// Minimal host so the layout counter reflects the render object, not the
/// decoration/scaffold rebuild around a full `MathField`.
class _StyleHost extends StatefulWidget {
  const _StyleHost({required this.style});
  final MathRenderStyle style;

  @override
  State<_StyleHost> createState() => _StyleHostState();
}

class _StyleHostState extends State<_StyleHost> {
  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: RenderMathEditable(root: _styleRoot, style: widget.style),
    ),
  );
}

void main() {
  test('selection rects agree with the linear-scan oracle', () {
    final random = math.Random(42);
    for (final count in <int>[5, 20, 60]) {
      final document = _document(count);
      final boxes = _hitBoxes(document);
      final map = LayoutHitMap(
        hitBoxes: boxes,
        placeholderRects: const <SourceRef, Rect>{},
        rootCaretRect: Rect.zero,
        document: document,
      );
      for (var i = 0; i < 25; i++) {
        final a = random.nextInt(count + 1);
        final b = random.nextInt(count + 1);
        final selection = MathSelection(
          base: MathPosition(offset: a),
          extent: MathPosition(offset: b),
        );
        final actual = map.selectionRects(selection);
        final expected = _slowRects(
          selection,
          document: document,
          hitBoxes: boxes,
        );
        check(actual.length).equals(expected.length);
        for (var r = 0; r < actual.length; r++) {
          check(actual[r].left).isCloseTo(expected[r].left, 1e-6);
          check(actual[r].right).isCloseTo(expected[r].right, 1e-6);
        }
      }
    }
  });

  test('a new full selection is linear in the atom count', () {
    final small = _document(200);
    final large = _document(400);
    final smallBoxes = _hitBoxes(small);
    final largeBoxes = _hitBoxes(large);
    final smallSelection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 200),
    );
    final largeSelection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 400),
    );
    const repeats = 40;

    // Warm up the JIT for both sizes so the measured rounds are steady state.
    _batchTime(small, smallBoxes, smallSelection, repeats: repeats);
    _batchTime(large, largeBoxes, largeSelection, repeats: repeats);

    // Interleave the two sizes and take the median of per-round ratios: a
    // machine-wide stall slows both rounds together and cancels out, instead
    // of producing a single spurious "large is 4x slower" sample.
    final ratios = <double>[];
    final largePerCall = <Duration>[];
    for (var round = 0; round < 9; round++) {
      final smallTime = _batchTime(
        small,
        smallBoxes,
        smallSelection,
        repeats: repeats,
      );
      final largeTime = _batchTime(
        large,
        largeBoxes,
        largeSelection,
        repeats: repeats,
      );
      ratios.add(largeTime.inMicroseconds / smallTime.inMicroseconds);
      largePerCall.add(largeTime ~/ repeats);
    }
    ratios.sort();
    final medianRatio = ratios[ratios.length ~/ 2];
    check(
      medianRatio,
      because:
          '400 atoms took a median ${medianRatio.toStringAsFixed(2)}x the '
          'time of 200 atoms; a quadratic scan would be close to 4x',
    ).isLessThan(3.5);
    largePerCall.sort();
    check(largePerCall[largePerCall.length ~/ 2].inMilliseconds)
        .isLessThan(500);
  });

  test('the selection-rect cache stays bounded', () {
    final document = _document(60);
    final map = LayoutHitMap(
      hitBoxes: _hitBoxes(document),
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: Rect.zero,
      document: document,
    );
    for (var i = 1; i <= 60; i++) {
      map.selectionRects(
        MathSelection(
          base: MathPosition(offset: 0),
          extent: MathPosition(offset: i),
        ),
      );
    }
    check(map.cachedSelectionCount).isLessThan(17);
  });

  test('glyph painters are bounded and disposed', () {
    final created = <TextPainter>[];
    TextPainter factory({
      required TextSpan text,
      required TextDirection textDirection,
    }) {
      final painter = TextPainter(text: text, textDirection: textDirection)
        ..layout();
      created.add(painter);
      return painter;
    }

    final painter = MathBoxPainter(20, createTextPainter: factory);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final font = const KatexFont(
      KatexFontFamily.main,
      KatexFontVariant.regular,
    );
    GlyphNode glyph(int codepoint) =>
        GlyphNode.fromCodepoint(codepoint: codepoint, font: font)!;

    for (var i = 0; i < 600; i++) {
      painter.paintGlyph(
        canvas,
        glyph(0x61 + i % 26),
        0,
        20,
        const Color(0xFF000000),
      );
    }
    check(painter.glyphCacheLength <= MathBoxPainter.maxGlyphCacheSize).isTrue;

    // A size change clears the cache and disposes everything in it.
    painter.fontSize = 30;
    check(painter.glyphCacheLength).equals(0);
    check(created.any((p) => p.debugDisposed)).isTrue;

    painter.dispose();
    check(created.every((p) => p.debugDisposed)).isTrue;
  });

  testWidgets('a colour-only style change does not relayout', (tester) async {
    Widget app({required Color color, double fontSize = 22}) => _StyleHost(
      style: MathRenderStyle(color: color, fontSize: fontSize),
    );
    await tester.pumpWidget(app(color: const Color(0xFF000000)));
    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    final before = box.debugLayoutCount;
    check(before).isGreaterThan(0);

    await tester.pumpWidget(app(color: const Color(0xFFAABBCC)));
    await tester.pump();
    check(box.debugLayoutCount).equals(before);

    await tester.pumpWidget(app(color: const Color(0xFFAABBCC), fontSize: 36));
    await tester.pump();
    check(box.debugLayoutCount).isGreaterThan(before);
  });
}
