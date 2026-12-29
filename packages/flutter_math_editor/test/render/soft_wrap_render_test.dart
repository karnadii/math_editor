import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:flutter_math_editor/src/render/soft_wrap.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
// ignore: implementation_imports
import 'package:math_editor_core/src/katex_bridge/soft_wrap_marker.dart';
// ignore: implementation_imports
import 'package:math_editor_core/src/selection/traversal.dart';

const _fontSize = 30.0;

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document, softWrap: true));

Widget _host(
  BoxNode root,
  MathDocument document, {
  required double viewportWidth,
  bool softWrap = true,
  ValueKey<String>? key,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: RenderMathEditable(
      key: key,
      root: root,
      document: document,
      style: const MathRenderStyle(fontSize: _fontSize),
      softWrap: softWrap,
      viewportWidth: viewportWidth,
    ),
  ),
);

Future<RenderMathEditableBox> _pump(
  WidgetTester tester,
  MathDocument document, {
  required double viewportWidth,
  BoxNode? root,
  bool softWrap = true,
}) async {
  await tester.pumpWidget(
    _host(
      root ?? _render(document),
      document,
      viewportWidth: viewportWidth,
      softWrap: softWrap,
    ),
  );
  return tester.renderObject<RenderMathEditableBox>(
    find.byType(RenderMathEditable),
  );
}

List<MathPosition> _allCarets(MathDocument document) {
  final result = <MathPosition>[];
  void walk(MathSlot slot, List<SlotSegment> path) {
    for (var offset = 0; offset <= slot.length; offset++) {
      result.add(MathPosition(slotPath: path, offset: offset));
      if (offset >= slot.length) continue;
      final child = slot.children[offset];
      for (var i = 0; i < child.slots.length; i++) {
        walk(child.slots[i], <SlotSegment>[...path, SlotSegment(child.id, i)]);
      }
    }
  }

  walk(document.root, const <SlotSegment>[]);
  return result;
}

List<HitBox> _atoms(RenderMathEditableBox box) => box.hitMap.hitBoxes
    .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
    .toList();

void main() {
  test(
    'layout partitions markers into original subtrees with a 0.25em gap',
    () {
      final document = LatexCodec.decode(r'x^2+y');
      final original = _render(document) as SpanNode;
      final root = SpanNode(
        original.children,
        color: '#123456',
        classes: const <String>['root-class'],
        sizeMultiplier: 1.25,
        sourceId: 'root-metadata',
      );
      final originalChildren = root.children
          .where(
            (node) =>
                node is! SpanNode ||
                !SoftWrapMarker.isReservedSourceId(node.sourceId.toString()),
          )
          .toList();

      final layout = layoutSoftWrap(
        root: root,
        fontSize: _fontSize,
        viewportWidth: 1,
      );

      check(layout.wrapped).isTrue;
      check(layout.lines.length).isGreaterThan(1);
      check(layout.root).isA<SpanNode>();
      final wrappedRoot = layout.root as SpanNode;
      check(wrappedRoot.color).equals(root.color);
      check(wrappedRoot.classes).deepEquals(root.classes);
      check(wrappedRoot.sizeMultiplier).equals(root.sizeMultiplier);
      check(wrappedRoot.sourceId).equals(root.sourceId);

      final preserved = <BoxNode>[
        for (final line in layout.lines) ...line.box.children,
      ];
      check(preserved.length).equals(originalChildren.length);
      for (var i = 0; i < preserved.length; i++) {
        check(identical(preserved[i], originalChildren[i])).isTrue;
      }

      for (var i = 1; i < layout.lines.length; i++) {
        final previous = layout.lines[i - 1];
        final line = layout.lines[i];
        final gap =
            line.baselineY -
            previous.baselineY -
            (previous.box.depth + line.box.height) * _fontSize;
        check(gap).isCloseTo(0.25 * _fontSize, 1e-9);
      }
    },
  );

  test('marker penalties choose the break and keep root line starts', () {
    BoxNode rootWithPenalties(List<int> penalties) {
      final children = <BoxNode>[];
      for (var i = 0; i < 3; i++) {
        if (i > 0) {
          children.add(
            SpanNode(
              const <BoxNode>[],
              sourceId: SoftWrapMarker.sourceId(i, penalty: penalties[i - 1]),
            ),
          );
        }
        children.add(KernNode(3));
      }
      return HBoxNode(children);
    }

    final preferred = layoutSoftWrap(
      root: rootWithPenalties([
        SoftWrapMarker.relationPenalty,
        SoftWrapMarker.ordinaryPenalty,
      ]),
      fontSize: 1,
      viewportWidth: 6,
    );
    check(preferred.wrapped).isTrue;
    check(preferred.lines.map((line) => line.box.width).toList())
        .deepEquals(<double>[3, 6]);
    check(preferred.rootLineStarts).deepEquals(<int>[0, 1]);

    final uniform = layoutSoftWrap(
      root: rootWithPenalties([
        SoftWrapMarker.ordinaryPenalty,
        SoftWrapMarker.ordinaryPenalty,
      ]),
      fontSize: 1,
      viewportWidth: 6,
    );
    check(uniform.lines.map((line) => line.box.width).toList())
        .deepEquals(<double>[6, 3]);
    check(uniform.rootLineStarts).deepEquals(<int>[0, 2]);

    final disabled = layoutSoftWrap(
      root: rootWithPenalties([
        SoftWrapMarker.relationPenalty,
        SoftWrapMarker.ordinaryPenalty,
      ]),
      fontSize: 1,
      viewportWidth: 6,
      breakPenalties: false,
    );
    check(disabled.lines.map((line) => line.box.width).toList())
        .deepEquals(uniform.lines.map((line) => line.box.width).toList());
    check(disabled.rootLineStarts).deepEquals(uniform.rootLineStarts);
  });

  test('a non-horizontal root is returned unchanged', () {
    final root = VListNode(
      positionType: VListPositionType.firstBaseline,
      children: const <VListChild>[VListChild.elem(HBoxNode(<BoxNode>[]))],
    );
    final layout = layoutSoftWrap(
      root: root,
      fontSize: _fontSize,
      viewportWidth: 1,
    );
    check(identical(layout.root, root)).isTrue;
    check(layout.wrapped).isFalse;
  });

  testWidgets('narrow layouts stack lines and assign every hit box a line', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final box = await _pump(tester, document, viewportWidth: 40);

    check(box.hitMap.lines.length).isGreaterThan(1);
    check(box.size.height)
        .isGreaterThan((box.root.height + box.root.depth) * _fontSize);
    for (final hit in _atoms(box)) {
      check(hit.line >= 0).isTrue;
      check(hit.line < box.hitMap.lines.length).isTrue;
      check(box.hitMap.lines[hit.line].rect.contains(hit.rect.center)).isTrue;
    }
    for (var i = 1; i < box.hitMap.lines.length; i++) {
      check(box.hitMap.lines[i].baselineY)
          .isGreaterThan(box.hitMap.lines[i - 1].baselineY);
    }
  });

  testWidgets('structured and multi-atom raw groups remain atomic', (
    tester,
  ) async {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        RawLatexNode(id: 'raw', latex: r'\frac{a}{b}'),
        FractionNode(
          id: 'fraction',
          numerator: MathSlot(<MathNode>[
            SymbolNode(id: 'c', value: 'c', kind: SymbolKind.variable),
            SymbolNode(id: 'd', value: 'd', kind: SymbolKind.variable),
          ]),
          denominator: MathSlot(<MathNode>[
            SymbolNode(id: 'e', value: 'e', kind: SymbolKind.variable),
          ]),
        ),
        SymbolNode(id: 'z', value: 'z', kind: SymbolKind.variable),
      ]),
    );
    final box = await _pump(tester, document, viewportWidth: 1);
    final atoms = _atoms(box);

    check(box.hitMap.lines.length).equals(3);
    final rawLines = atoms
        .where(
          (hit) =>
              hit.ref.nodeId == 'raw' ||
              hit.position.slotPath.any((segment) => segment.nodeId == 'raw'),
        )
        .map((hit) => hit.line)
        .toSet();
    final fractionLines = atoms
        .where(
          (hit) => hit.position.slotPath.any(
            (segment) => segment.nodeId == 'fraction',
          ),
        )
        .map((hit) => hit.line)
        .toSet();
    check(rawLines.length).equals(1);
    check(fractionLines.length).equals(1);
    check(rawLines.single).equals(0);
    check(fractionLines.single).equals(1);
  });

  testWidgets('an unbreakable overwide group overflows without being split', (
    tester,
  ) async {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        RawLatexNode(id: 'raw', latex: 'abcdefghij'),
        SymbolNode(id: 'z', value: 'z', kind: SymbolKind.variable),
      ]),
    );
    final box = await _pump(tester, document, viewportWidth: 20);
    final raw = _atoms(box).firstWhere((hit) => hit.ref.nodeId == 'raw');

    check(box.hitMap.lines.length).equals(2);
    check(raw.line).equals(0);
    check(box.hitMap.lines.first.rect.width).isGreaterThan(20);
    check(box.size.width).isCloseTo(box.hitMap.lines.first.rect.width, 1e-9);
  });

  testWidgets('dimensions, dry layout, intrinsics, and baseline use wrapping', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final root = _render(document);
    final narrow = await _pump(tester, document, viewportWidth: 40, root: root);
    final narrowHeight = narrow.size.height;
    final constraints = const BoxConstraints(maxWidth: 40);
    final dry = narrow.getDryLayout(constraints);

    check(dry).equals(narrow.size);
    check(narrow.computeMinIntrinsicHeight(40)).isCloseTo(narrowHeight, 1e-9);
    check(narrow.computeMaxIntrinsicHeight(40)).isCloseTo(narrowHeight, 1e-9);
    check(narrow.computeMinIntrinsicHeight(1000)).isLessThan(narrowHeight);
    final minWidth = narrow.computeMinIntrinsicWidth(1000);
    final maxWidth = narrow.computeMaxIntrinsicWidth(1000);
    check(minWidth).isGreaterThan(0);
    check(minWidth <= maxWidth).isTrue;
    check(maxWidth).isCloseTo(root.width * _fontSize, 1e-9);
    final baseline = narrow.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    final dryBaseline = narrow.computeDryBaseline(
      constraints,
      TextBaseline.alphabetic,
    );
    check(baseline).isNotNull;
    check(baseline!).isCloseTo(narrow.hitMap.lines.first.baselineY, 1e-9);
    check(dryBaseline).equals(baseline);
  });

  testWidgets('width-only resize reuses the render object and root identity', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final root = _render(document);
    const key = ValueKey<String>('resize');
    await tester.pumpWidget(_host(root, document, viewportWidth: 40, key: key));
    final box = tester.renderObject<RenderMathEditableBox>(find.byKey(key));
    final before = box.debugLayoutCount;
    check(box.hitMap.lines.length).isGreaterThan(1);

    await tester.pumpWidget(
      _host(root, document, viewportWidth: 1000, key: key),
    );
    final resized = tester.renderObject<RenderMathEditableBox>(find.byKey(key));

    check(identical(resized, box)).isTrue;
    check(identical(resized.root, root)).isTrue;
    check(resized.debugLayoutCount).isGreaterThan(before);
    check(resized.hitMap.lines.length).equals(1);
  });

  testWidgets('the inherited viewport scope supplies the wrap width', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c');
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SoftWrapViewportScope(
          viewportWidth: 40,
          child: RenderMathEditable(
            root: _render(document),
            document: document,
            style: const MathRenderStyle(fontSize: _fontSize),
            softWrap: true,
          ),
        ),
      ),
    );
    final box = tester.renderObject<RenderMathEditableBox>(
      find.byType(RenderMathEditable),
    );
    check(box.viewportWidth).equals(40);
    check(box.hitMap.lines.length).isGreaterThan(1);
  });

  testWidgets('every caret has a line-specific nonempty rect', (tester) async {
    final document = LatexCodec.decode(r'\frac{a+b}{c}+x^2+y');
    final box = await _pump(tester, document, viewportWidth: 55);

    for (final position in _allCarets(document)) {
      final rect = box.hitMap.caretRect(position);
      final line = box.hitMap.lineForCaret(position);
      check(rect.height, because: '$position -> $rect').isGreaterThan(0);
      check(line >= 0).isTrue;
      check(line < box.hitMap.lines.length).isTrue;
      check(
        rect.top <= box.hitMap.lines[line].rect.bottom &&
            rect.bottom >= box.hitMap.lines[line].rect.top,
        because: '$position rect=$rect line=${box.hitMap.lines[line]}',
      ).isTrue;
      if (position.slotPath.isEmpty) {
        check(rect.top).isCloseTo(box.hitMap.lines[line].rect.top, 1e-9);
        check(rect.bottom).isCloseTo(box.hitMap.lines[line].rect.bottom, 1e-9);
      }
    }
  });

  testWidgets(
    'a boundary caret follows the next line and document end is last',
    (tester) async {
      final document = LatexCodec.decode(r'a+b+c');
      // A one-pixel viewport puts every root group on its own line, so the
      // boundary before group k is exactly the start of line k.
      final box = await _pump(tester, document, viewportWidth: 1);
      check(box.hitMap.lines.length).equals(document.root.length);

      for (var offset = 1; offset < document.root.length; offset++) {
        final boundary = MathPosition(offset: offset);
        check(box.hitMap.lineForCaret(boundary)).equals(offset);
        check(box.hitMap.caretRect(boundary).top)
            .isCloseTo(box.hitMap.lines[offset].rect.top, 1e-9);
      }
      final end = MathPosition(offset: document.root.length);
      check(box.hitMap.lineForCaret(end)).equals(box.hitMap.lines.length - 1);
      check(box.hitMap.caretRect(end).top)
          .isCloseTo(box.hitMap.lines.last.rect.top, 1e-9);
    },
  );

  testWidgets('atom halves and blank-space taps clamp on their visual line', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final box = await _pump(tester, document, viewportWidth: 40);

    for (final hit in _atoms(box)) {
      check(
        box.hitMap.resolveTap(Offset(hit.rect.left + 1, hit.rect.center.dy)),
      ).equals(hit.position);
      check(
        box.hitMap.resolveTap(Offset(hit.rect.right - 1, hit.rect.center.dy)),
      ).equals(moveRight(document, hit.position));
    }

    for (var line = 0; line < box.hitMap.lines.length; line++) {
      final rootCarets = <MathPosition>[
        for (var offset = 0; offset <= document.root.length; offset++)
          MathPosition(offset: offset),
      ].where((position) => box.hitMap.lineForCaret(position) == line).toList();
      final y = box.hitMap.lines[line].rect.center.dy;
      check(box.hitMap.resolveTap(Offset(-1000, y))).equals(rootCarets.first);
      check(box.hitMap.resolveTap(Offset(1000, y))).equals(rootCarets.last);
    }
  });

  testWidgets('cross-line selection produces one highlight run per line', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final box = await _pump(tester, document, viewportWidth: 40);
    final rects = box.hitMap.selectionRects(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: document.root.length),
      ),
    );

    check(rects.length).equals(box.hitMap.lines.length);
    for (var line = 0; line < rects.length; line++) {
      final lineRects = _atoms(box)
          .where((hit) => hit.line == line)
          .map((hit) => hit.rect);
      for (final atomRect in lineRects) {
        check(rects[line].expandToInclude(atomRect)).equals(rects[line]);
      }
    }
  });

  testWidgets('visual Up/Down uses adjacent lines and exposes enablement', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+b+c+d');
    final box = await _pump(tester, document, viewportWidth: 40);
    final start = MathPosition(offset: 0);
    final down = box.hitMap.resolveVerticalMove(start, up: false);

    check(down).isNotNull;
    check(box.hitMap.lineForCaret(down!))
        .equals(box.hitMap.lineForCaret(start) + 1);
    check(box.hitMap.canMoveVertically(start, up: false)).isTrue;
    check(box.hitMap.canMoveVertically(start, up: true)).isFalse;
    final up = box.hitMap.resolveVerticalMove(down, up: true);
    check(up).isNotNull;
    check(box.hitMap.lineForCaret(up!)).equals(0);
    final end = MathPosition(offset: document.root.length);
    check(box.hitMap.canMoveVertically(end, up: false)).isFalse;
  });

  testWidgets('root vertical movement falls back to nested structure carets', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'a+c+\frac{a}{b}');
    final box = await _pump(tester, document, viewportWidth: 1);
    final beforeFraction = MathPosition(offset: 4);
    final down = box.hitMap.resolveVerticalMove(beforeFraction, up: false);

    check(box.hitMap.lineForCaret(beforeFraction))
        .equals(box.hitMap.lines.length - 1);
    check(down).isNotNull;
    check(down!.slotPath).isNotEmpty;
    final fraction = document.root.children.last as FractionNode;
    check(down.slotPath.first.nodeId).equals(fraction.id);
    check(down.slotPath.first.slotIndex).equals(1);
  });

  testWidgets(
    'reserved markers are absent from hit data but raw allowbreak stays',
    (tester) async {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          SymbolNode(id: 'a', value: 'a', kind: SymbolKind.variable),
          RawLatexNode(id: 'raw', latex: r'\allowbreak'),
          SymbolNode(id: 'b', value: 'b', kind: SymbolKind.variable),
        ]),
      );
      final box = await _pump(tester, document, viewportWidth: 1000);

      for (final hit in box.hitMap.hitBoxes) {
        check(SoftWrapMarker.isReservedSourceId(hit.ref.nodeId)).isFalse;
        check(() => SourceRef.parse(hit.ref.format())).returnsNormally();
      }
      check(_atoms(box).any((hit) => hit.ref.nodeId == 'raw')).isTrue;
      check(box.hitMap.lines.length).equals(1);
    },
  );

  testWidgets(
    'explicit raw line breaks bypass soft wrapping but retain lines',
    (tester) async {
      final document = MathDocument(
        root: MathSlot(<MathNode>[
          RawLatexNode(id: 'lines', latex: r'a\\b'),
          SymbolNode(id: 'c', value: 'c', kind: SymbolKind.variable),
        ]),
      );
      final root = _render(document);
      final layout = layoutSoftWrap(
        root: root,
        fontSize: _fontSize,
        viewportWidth: 1,
      );
      check(identical(layout.root, root)).isTrue;
      check(layout.wrapped).isFalse;
      check(layout.lines.length).equals(2);

      final box = await _pump(tester, document, viewportWidth: 1, root: root);
      check(identical(box.root, root)).isTrue;
      check(box.hitMap.lines.length).equals(2);
      check(box.size.width).isCloseTo(root.width * _fontSize, 1e-9);
      check(box.size.height)
          .isCloseTo((root.height + root.depth) * _fontSize, 1e-9);
    },
  );

  testWidgets('explicit raw second-line hits, carets, taps, and selection '
      'use line one', (tester) async {
    final document = MathDocument(
      root: MathSlot(<MathNode>[
        RawLatexNode(id: 'lines', latex: r'a\\b'),
        SymbolNode(id: 'c', value: 'c', kind: SymbolKind.variable),
      ]),
    );
    final root = _render(document) as SpanNode;
    final vlist = root.children.single as VListNode;
    final layout = layoutSoftWrap(
      root: root,
      fontSize: _fontSize,
      viewportWidth: 1,
    );
    check(layout.nodeLines[vlist.positions[1].box]).equals(1);

    final box = await _pump(tester, document, viewportWidth: 1, root: root);
    final secondLine = box.hitMap.lines[1];
    final secondLineHits = box.hitMap.hitBoxes
        .where((hit) => secondLine.rect.contains(hit.rect.center))
        .toList();
    check(secondLineHits).isNotEmpty;
    for (final hit in secondLineHits) {
      check(hit.line, because: '${hit.ref} ${hit.rect}').equals(1);
    }

    final beforeC = MathPosition(offset: 1);
    final end = MathPosition(offset: 2);
    check(box.hitMap.lineForCaret(beforeC)).equals(1);
    check(box.hitMap.lineForCaret(end)).equals(1);
    final c = secondLineHits.firstWhere(
      (hit) => hit.ref == SourceRef.atom(document.root.children[1].id),
    );
    check(box.hitMap.resolveTap(Offset(c.rect.left + 1, c.rect.center.dy)))
        .equals(beforeC);
    check(box.hitMap.resolveTap(Offset(1000, secondLine.rect.center.dy)))
        .equals(end);

    final selectionRects = box.hitMap.selectionRects(
      MathSelection(base: beforeC, extent: end),
    );
    check(selectionRects).isNotEmpty;
    for (final rect in selectionRects) {
      check(secondLine.rect.contains(rect.center)).isTrue;
    }
  });
}
