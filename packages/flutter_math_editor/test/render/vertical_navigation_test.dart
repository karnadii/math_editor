/// Spatial Up/Down navigation tests.
///
/// Core enumerates the stacked carets; these tests verify that the Flutter
/// half picks the one whose painted x is closest, and that the public
/// [LayoutHitMap.resolveVerticalMove] behaves at the document edges.
library;

import 'package:checks/checks.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show KatexLowering, SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/render_math_editable.dart';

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

MathPosition _slot(String nodeId, int slotIndex, int offset) => MathPosition(
  slotPath: <SlotSegment>[SlotSegment(nodeId, slotIndex)],
  offset: offset,
);

/// A hit box whose rect is centred on [centerX]; the ref is irrelevant to
/// vertical resolution.
HitBox _box(MathPosition position, double centerX) => HitBox(
  rect: Rect.fromLTWH(centerX - 2, 0, 4, 10),
  ref: SourceRef.atom('box'),
  position: position,
  baselineY: 10,
);

/// Test-only intent issued by the Up/Down shortcuts below.
class _VerticalMoveIntent extends Intent {
  const _VerticalMoveIntent({required this.up});

  final bool up;
}

void main() {
  testWidgets('a numerator caret moves to the nearest denominator caret '
      'and back', (tester) async {
    final document = LatexCodec.decode(r'\frac{a}{b}');
    final fraction = document.root.children.single as FractionNode;
    final box = await _pump(tester, document);

    final numerator = _slot(fraction.id, 0, 0);
    final denominator = _slot(fraction.id, 1, 0);

    final down = box.hitMap.resolveVerticalMove(numerator, up: false);
    check(down).isNotNull;
    check(down!).equals(denominator);
    check(box.hitMap.resolveVerticalMove(down, up: true)).equals(numerator);
  });

  testWidgets('a superscript caret moves to the base caret and back', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x^2');
    final script = document.root.children.last as ScriptNode;
    final box = await _pump(tester, document);

    final superscript = _slot(script.id, 0, 0);
    final base = MathPosition(offset: 1);

    final down = box.hitMap.resolveVerticalMove(superscript, up: false);
    check(down).isNotNull;
    check(down!).equals(base);
    check(box.hitMap.resolveVerticalMove(base, up: true)).equals(superscript);
  });

  testWidgets('a big operator base moves to its upper and lower limits', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\sum_{i=1}^n');
    final box = await _pump(tester, document);
    final base = MathPosition(offset: 0);

    final up = box.hitMap.resolveVerticalMove(base, up: true);
    check(up).isNotNull;
    // Slot 1 is the upper limit; slot 0 is the lower limit.
    check(up!.slotPath.last.slotIndex).equals(1);

    final down = box.hitMap.resolveVerticalMove(base, up: false);
    check(down).isNotNull;
    check(down!.slotPath.last.slotIndex).equals(0);
  });

  testWidgets('a big operator lower limit moves to the nearer limit', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\sum_{i=1}^n');
    final big = document.root.children.single as BigOpNode;
    final lower = _slot(big.id, 0, 0);
    final upper = _slot(big.id, 1, 0);
    final base = MathPosition(offset: 0);

    // Controlled x: lower=0, upper=1, base=100. The second upper caret is
    // parked far away so both moves have one clearly nearest candidate.
    final hitMap = LayoutHitMap(
      hitBoxes: <HitBox>[
        // Reverse order keeps explicit rects ahead of generated `next` rects.
        _box(_slot(big.id, 1, 1), 500),
        _box(upper, 1),
        _box(lower, 0),
        _box(base, 100),
      ],
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: const Rect.fromLTWH(1000, 0, 4, 10),
      document: document,
    );

    check(hitMap.resolveVerticalMove(lower, up: true)).equals(upper);
    check(hitMap.resolveVerticalMove(upper, up: false)).equals(lower);
  });

  testWidgets('the nearest-x caret wins with a long denominator', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a}{bcd}');
    final fraction = document.root.children.single as FractionNode;
    final from = _slot(fraction.id, 0, 0);
    MathPosition den(int offset) => _slot(fraction.id, 1, offset);

    // Two of the five denominator carets are clearly nearer to the current
    // caret at x=40: caret 1 at x=20 (the winner) and caret 0 at x=100.
    final hitMap = LayoutHitMap(
      hitBoxes: <HitBox>[
        // Reverse order keeps explicit rects ahead of generated `next` rects.
        _box(den(4), 400),
        _box(den(3), 300),
        _box(den(2), 200),
        _box(den(1), 40),
        _box(den(0), 100),
        _box(from, 45),
      ],
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: Rect.zero,
      document: document,
    );

    check(hitMap.caretRect(den(1)).center.dx).isCloseTo(40, 1e-6);
    check(hitMap.caretRect(den(0)).center.dx).isCloseTo(100, 1e-6);
    check(hitMap.caretRect(from).center.dx).isCloseTo(45, 1e-6);
    check(hitMap.resolveVerticalMove(from, up: false)).equals(den(1));
  });

  testWidgets('ties go to the earlier candidate', (tester) async {
    final document = LatexCodec.decode(r'\frac{a}{b}');
    final fraction = document.root.children.single as FractionNode;
    final from = _slot(fraction.id, 0, 0);
    final first = _slot(fraction.id, 1, 0);
    final second = _slot(fraction.id, 1, 1);

    // Both denominator candidates are 20 px from the caret at x=40.
    final hitMap = LayoutHitMap(
      hitBoxes: <HitBox>[_box(second, 60), _box(first, 20), _box(from, 40)],
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: Rect.zero,
      document: document,
    );

    check(hitMap.resolveVerticalMove(from, up: false)).equals(first);
  });

  testWidgets('a caret without a painted atom uses the structure extent '
      '', (tester) async {
    final document = LatexCodec.decode(r'\frac{a}{b}');
    final fraction = document.root.children.single as FractionNode;
    final from = _slot(fraction.id, 0, 0);
    final near = _slot(fraction.id, 1, 0);
    final far = _slot(fraction.id, 1, 1);

    // No hit box is registered for [from]. Before, it fell back to the
    // root caret rect (x=8), which also fed vertical resolution. Now the
    // fraction's subtree extent supplies a real rect at its left edge (x=18).
    final hitMap = LayoutHitMap(
      hitBoxes: <HitBox>[_box(far, 100), _box(near, 20)],
      placeholderRects: const <SourceRef, Rect>{},
      rootCaretRect: const Rect.fromLTWH(8, 0, 4, 10),
      document: document,
    );

    check(
      hitMap.caretRect(from).left,
      because: 'before: x=8 root fallback',
    ).isGreaterThan(hitMap.rootCaretRect.left);
    check(hitMap.resolveVerticalMove(from, up: false)).equals(near);
  });

  testWidgets('Up at the top and Down at the bottom return null', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a}{b}');
    final fraction = document.root.children.single as FractionNode;
    final box = await _pump(tester, document);

    check(box.hitMap.resolveVerticalMove(_slot(fraction.id, 0, 0), up: true))
        .isNull;
    check(box.hitMap.resolveVerticalMove(_slot(fraction.id, 1, 0), up: false))
        .isNull;
  });

  testWidgets('Up/Down shortcuts resolve a move and update the caret', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a}{b}');
    final fraction = document.root.children.single as FractionNode;
    final numerator = _slot(fraction.id, 0, 0);
    final denominator = _slot(fraction.id, 1, 0);

    MathPosition caret = numerator;
    RenderMathEditableBox? box;
    final focusNode = FocusNode();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: Actions(
            actions: <Type, Action<Intent>>{
              _VerticalMoveIntent: CallbackAction<_VerticalMoveIntent>(
                onInvoke: (intent) {
                  final target = box?.hitMap.resolveVerticalMove(
                    caret,
                    up: intent.up,
                  );
                  if (target != null) caret = target;
                  return null;
                },
              ),
            },
            child: Shortcuts(
              shortcuts: <ShortcutActivator, Intent>{
                const SingleActivator(LogicalKeyboardKey.arrowUp):
                    const _VerticalMoveIntent(up: true),
                const SingleActivator(LogicalKeyboardKey.arrowDown):
                    const _VerticalMoveIntent(up: false),
              },
              child: Focus(
                focusNode: focusNode,
                autofocus: true,
                child: RenderMathEditable(
                  root: _render(document),
                  document: document,
                  style: const MathRenderStyle(fontSize: 30),
                  onRenderObjectCreated: (value) => box = value,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    focusNode.requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    check(caret).equals(denominator);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    check(caret).equals(numerator);

    focusNode.dispose();
  });
}
