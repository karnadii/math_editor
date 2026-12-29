import 'package:checks/checks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';
import 'package:math_editor_core/src/selection/traversal.dart';

BoxNode _render(MathDocument document) =>
    renderNodesToBox(KatexLowering.lower(document));

Future<RenderMathEditableBox> _pump(
  WidgetTester tester,
  MathDocument document, {
  double fontSize = 30,
}) async {
  RenderMathEditableBox? renderBox;
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: RenderMathEditable(
          root: _render(document),
          document: document,
          style: MathRenderStyle(fontSize: fontSize),
          onRenderObjectCreated: (box) => renderBox = box,
        ),
      ),
    ),
  );
  check(renderBox).isNotNull;
  return renderBox!;
}

/// Hit boxes that tag an atom (as opposed to an empty-slot placeholder).
List<HitBox> _atoms(LayoutHitMap hitMap) => hitMap.hitBoxes
    .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
    .toList();

void main() {
  testWidgets('sizes to the box bounds and reports the root baseline', (
    tester,
  ) async {
    const fontSize = 30.0;
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document, fontSize: fontSize);
    final root = box.root;

    check(box.size.width).isCloseTo(root.width * fontSize, 1e-6);
    check(box.size.height)
        .isCloseTo((root.height + root.depth) * fontSize, 1e-6);
    final baseline = box.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    check(baseline).isNotNull;
    check(baseline!).isCloseTo(root.height * fontSize, 1e-6);
  });

  testWidgets('records a hit box for every atom', (tester) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);

    final refs = box.hitMap.hitBoxes.map((hit) => hit.ref).toSet();
    for (final child in document.root.children) {
      check(refs.contains(SourceRef.atom(child.id))).isTrue;
    }
    for (final hit in box.hitMap.hitBoxes) {
      check(hit.rect.width).isGreaterThan(0);
      check(hit.position.offset >= 0).isTrue;
    }
  });

  testWidgets('records placeholder rects for empty slots', (tester) async {
    final document = LatexCodec.decode(r'\frac{}{}');
    final box = await _pump(tester, document);
    final fraction = document.root.children.single as FractionNode;

    final numerator = box.hitMap.placeholderRect(
      SourceRef.slot(fraction.id, 0),
    );
    final denominator = box.hitMap.placeholderRect(
      SourceRef.slot(fraction.id, 1),
    );
    check(numerator).isNotNull;
    check(denominator).isNotNull;
    check(numerator!.width).isGreaterThan(0);
    check(denominator!.width).isGreaterThan(0);

    final caret = box.hitMap.caretRect(
      MathPosition(slotPath: const [], offset: 0),
    );
    check(caret).isNotNull;
  });

  testWidgets('records the empty root slot placeholder', (tester) async {
    final document = LatexCodec.decode('');
    final box = await _pump(tester, document);

    check(box.hitMap.placeholderRect(SourceRef.root)).isNotNull;
  });

  testWidgets('every atom in a nested fixture has before/after halves', (
    tester,
  ) async {
    // A fraction inside a radical, with a script on each fraction operand.
    final document = LatexCodec.decode(r'\sqrt{\frac{x^2}{y_1}+a}');
    final box = await _pump(tester, document);
    final atoms = _atoms(box.hitMap);

    check(atoms.length).isGreaterThan(0);
    for (final hit in atoms) {
      final before = box.hitMap.resolveTap(
        Offset(hit.rect.left + 1, hit.rect.center.dy),
      );
      check(before).equals(hit.position);

      final after = box.hitMap.resolveTap(
        Offset(hit.rect.right - 1, hit.rect.center.dy),
      );
      check(after).equals(moveRight(document, hit.position));
    }
  });

  testWidgets('taps inside empty-slot placeholders land inside the slot', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{}{}');
    final fraction = document.root.children.single as FractionNode;
    final box = await _pump(tester, document);

    for (var slotIndex = 0; slotIndex < 2; slotIndex++) {
      final rect = box.hitMap.placeholderRect(
        SourceRef.slot(fraction.id, slotIndex),
      );
      check(rect).isNotNull;
      final tapped = box.hitMap.resolveTap(rect!.center);
      check(tapped).equals(
        MathPosition(
          slotPath: <SlotSegment>[SlotSegment(fraction.id, slotIndex)],
          offset: 0,
        ),
      );
    }
  });

  testWidgets('taps inside an empty script slot land inside that slot', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\sqrt{x^{}}');
    final radical = document.root.children.single as RadicalNode;
    final script = radical.radicand.children.last as ScriptNode;
    final box = await _pump(tester, document);

    final rect = box.hitMap.placeholderRect(SourceRef.slot(script.id, 0));
    check(rect).isNotNull;
    final tapped = box.hitMap.resolveTap(rect!.center);
    check(tapped).equals(
      MathPosition(
        slotPath: <SlotSegment>[
          SlotSegment(radical.id, 0),
          SlotSegment(script.id, 0),
        ],
        offset: 0,
      ),
    );
  });

  testWidgets('taps inside the empty root slot land at the root caret', (
    tester,
  ) async {
    final document = LatexCodec.decode('');
    final box = await _pump(tester, document);

    final rect = box.hitMap.placeholderRect(SourceRef.root);
    check(rect).isNotNull;
    check(box.hitMap.resolveTap(rect!.center)).equals(MathPosition(offset: 0));
  });

  testWidgets('all placeholder visuals have non-empty rects', (tester) async {
    final document = LatexCodec.decode(r'\sqrt{x^{}}');
    final box = await _pump(tester, document);
    final placeholders = box.hitMap.hitBoxes
        .where((hit) => hit.ref.isRoot || hit.ref.slotIndex != null)
        .toList();

    check(placeholders).isNotEmpty;
    for (final hit in placeholders) {
      check(hit.rect.width).isGreaterThan(0);
      check(hit.rect.height).isGreaterThan(0);
      check(box.hitMap.placeholderRect(hit.ref)).isNotNull;
    }
  });

  testWidgets('the smallest rect wins when hit boxes overlap', (tester) async {
    final outer = HitBox(
      rect: const Rect.fromLTWH(0, 0, 100, 100),
      ref: SourceRef.atom('outer'),
      position: MathPosition(offset: 2),
      baselineY: 100,
    );
    final inner = HitBox(
      rect: const Rect.fromLTWH(10, 10, 20, 20),
      ref: SourceRef.atom('inner'),
      position: MathPosition(offset: 1),
      baselineY: 20,
    );
    final hitMap = LayoutHitMap(
      hitBoxes: <HitBox>[outer, inner],
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: Rect.zero,
      document: LatexCodec.decode(r'x+y'),
    );

    check(hitMap.resolveTap(const Offset(11, 20))).equals(inner.position);
  });

  testWidgets('a tap outside all boxes resolves to a stable nearest caret', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);
    final atoms = _atoms(box.hitMap);
    final last = atoms.last;
    final y = box.hitMap.rootCaretRect.center.dy;

    final farRight = box.hitMap.resolveTap(Offset(10000, y));
    check(farRight).equals(moveRight(document, last.position));
    check(farRight).equals(box.hitMap.resolveTap(Offset(10000, y)));

    final farLeft = box.hitMap.resolveTap(Offset(-10000, y));
    check(farLeft).equals(atoms.first.position);
    check(farLeft).equals(box.hitMap.resolveTap(Offset(-10000, y)));
  });
}
