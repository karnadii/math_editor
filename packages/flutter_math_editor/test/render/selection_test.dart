import 'package:checks/checks.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_math_editor/flutter_math_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart' show KatexLowering;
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

/// The first atom hit box whose caret starts in slot [slotIndex] of [nodeId].
HitBox _atomInSlot(LayoutHitMap hitMap, String nodeId, int slotIndex) =>
    hitMap.hitBoxes.firstWhere(
      (hit) =>
          !hit.ref.isRoot &&
          hit.ref.slotIndex == null &&
          hit.position.slotPath.length == 1 &&
          hit.position.slotPath.first.nodeId == nodeId &&
          hit.position.slotPath.first.slotIndex == slotIndex,
    );

/// Host that turns a horizontal drag into a selection via `resolveTap`.
class _DragSelectHost extends StatefulWidget {
  const _DragSelectHost({
    required this.document,
    required this.onSelection,
    required this.onRenderObjectCreated,
  });

  final MathDocument document;
  final ValueChanged<MathSelection?> onSelection;
  final ValueChanged<RenderMathEditableBox?> onRenderObjectCreated;

  @override
  State<_DragSelectHost> createState() => _DragSelectHostState();
}

class _DragSelectHostState extends State<_DragSelectHost> {
  RenderMathEditableBox? _box;
  MathPosition? _base;

  void _update(MathSelection? selection) {
    final box = _box;
    if (box != null) {
      box.applyViewState(
        caretPosition: box.caretPosition,
        selection: selection,
        errorNodeIds: box.errorNodeIds,
      );
    }
    widget.onSelection(selection);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (details) {
        final box = _box;
        if (box == null) return;
        final start = box.hitMap.resolveTap(
          box.globalToLocal(details.globalPosition),
        );
        _base = start;
        _update(MathSelection.collapsed(start));
      },
      onHorizontalDragUpdate: (details) {
        final box = _box;
        final base = _base;
        if (box == null || base == null) return;
        final extent = box.hitMap.resolveTap(
          box.globalToLocal(details.globalPosition),
        );
        _update(MathSelection(base: base, extent: extent));
      },
      onHorizontalDragEnd: (_) => _base = null,
      child: RenderMathEditable(
        root: _render(widget.document),
        document: widget.document,
        style: MathRenderStyle(fontSize: 30),
        onRenderObjectCreated: (box) {
          _box = box;
          widget.onRenderObjectCreated(box);
        },
      ),
    );
  }
}

class _ExtendLeftIntent extends Intent {
  const _ExtendLeftIntent();
}

class _ExtendRightIntent extends Intent {
  const _ExtendRightIntent();
}

/// Host that maps Shift+Left/Shift+Right to core selection extension.
class _ShiftSelectHost extends StatefulWidget {
  const _ShiftSelectHost({
    required this.document,
    required this.onSelection,
    required this.onRenderObjectCreated,
  });

  final MathDocument document;
  final ValueChanged<MathSelection?> onSelection;
  final ValueChanged<RenderMathEditableBox?> onRenderObjectCreated;

  @override
  State<_ShiftSelectHost> createState() => _ShiftSelectHostState();
}

class _ShiftSelectHostState extends State<_ShiftSelectHost> {
  RenderMathEditableBox? _box;
  MathSelection? _selection;

  void _extend(int delta) {
    final current =
        _selection ?? MathSelection.collapsed(MathPosition(offset: 0));
    final next = delta < 0
        ? moveLeftSelection(widget.document, current, extend: true)
        : moveRightSelection(widget.document, current, extend: true);
    _selection = next;
    final box = _box;
    if (box != null) {
      box.applyViewState(
        caretPosition: box.caretPosition,
        selection: next,
        errorNodeIds: box.errorNodeIds,
      );
    }
    widget.onSelection(next);
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: <ShortcutActivator, Intent>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true):
            const _ExtendLeftIntent(),
        const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true):
            const _ExtendRightIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _ExtendLeftIntent: CallbackAction<_ExtendLeftIntent>(
            onInvoke: (_) {
              _extend(-1);
              return null;
            },
          ),
          _ExtendRightIntent: CallbackAction<_ExtendRightIntent>(
            onInvoke: (_) {
              _extend(1);
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: RenderMathEditable(
            root: _render(widget.document),
            document: widget.document,
            style: MathRenderStyle(fontSize: 30),
            onRenderObjectCreated: (box) {
              _box = box;
              widget.onRenderObjectCreated(box);
            },
          ),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('selectionRects merges the covered atoms into a run', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);
    final atoms = box.hitMap.hitBoxes
        .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
        .toList();

    final selection = MathSelection(
      base: MathPosition(offset: 0),
      extent: MathPosition(offset: 3),
    );
    final rects = box.hitMap.selectionRects(selection);

    check(rects.length).equals(1);
    check(rects.single.left).isCloseTo(atoms.first.rect.left, 1e-6);
    check(rects.single.right).isCloseTo(atoms.last.rect.right, 1e-6);
  });

  testWidgets('selectionRects covers only the atoms inside a partial range', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);
    final first = box.hitMap.hitBoxes.firstWhere(
      (hit) => !hit.ref.isRoot && hit.ref.slotIndex == null,
    );

    final rects = box.hitMap.selectionRects(
      MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 1),
      ),
    );

    check(rects.length).equals(1);
    check(rects.single.left).isCloseTo(first.rect.left, 1e-6);
    check(rects.single.right).isCloseTo(first.rect.right, 1e-6);
  });

  testWidgets('a collapsed selection has no highlight rects', (tester) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);

    check(
      box.hitMap.selectionRects(
        MathSelection.collapsed(MathPosition(offset: 1)),
      ),
    ).isEmpty;
  });

  testWidgets('raw and normalized selections share one highlight cache entry', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a+b}{c}');
    final box = await _pump(tester, document);
    final fraction = document.root.children.single as FractionNode;
    final raw = MathSelection(
      base: _atomInSlot(box.hitMap, fraction.id, 0).position,
      extent: _atomInSlot(box.hitMap, fraction.id, 1).position,
    );

    final rawRects = box.hitMap.selectionRects(raw);
    final normalizedRects = box.hitMap.selectionRects(raw.normalized(document));

    check(identical(rawRects, normalizedRects)).isTrue;
    check(rawRects).isNotEmpty;
  });

  testWidgets('setting selection repaints without re-layout', (tester) async {
    final document = LatexCodec.decode(r'x+y');
    final box = await _pump(tester, document);
    final hitMapBefore = box.hitMap;
    check(box.debugNeedsLayout).isFalse;

    box.applyViewState(
      caretPosition: box.caretPosition,
      selection: MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: 2),
      ),
      errorNodeIds: box.errorNodeIds,
    );

    check(box.debugNeedsPaint).isTrue;
    check(box.debugNeedsLayout).isFalse;
    await tester.pump();
    check(identical(box.hitMap, hitMapBefore)).isTrue;
  });

  testWidgets('Shift+Arrow moves the extent and keeps the base', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'x+y');
    MathSelection? reported;
    RenderMathEditableBox? box;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: _ShiftSelectHost(
            document: document,
            onSelection: (selection) => reported = selection,
            onRenderObjectCreated: (value) => box = value,
          ),
        ),
      ),
    );
    await tester.pump();
    check(box).isNotNull;

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);

    check(reported).isNotNull;
    check(reported!.base).equals(MathPosition(offset: 0));
    check(reported!.extent).equals(MathPosition(offset: 2));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);

    check(reported!.base).equals(MathPosition(offset: 0));
    check(reported!.extent).equals(MathPosition(offset: 1));
  });

  testWidgets('dragging across slots normalizes to whole siblings', (
    tester,
  ) async {
    final document = LatexCodec.decode(r'\frac{a+b}{c}');
    final fraction = document.root.children.single as FractionNode;
    MathSelection? reported;
    RenderMathEditableBox? box;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: _DragSelectHost(
            document: document,
            onSelection: (selection) => reported = selection,
            onRenderObjectCreated: (value) => box = value,
          ),
        ),
      ),
    );
    await tester.pump();
    check(box).isNotNull;
    final renderBox = box!;

    final numerator = _atomInSlot(renderBox.hitMap, fraction.id, 0);
    final denominator = _atomInSlot(renderBox.hitMap, fraction.id, 1);
    final start = renderBox.localToGlobal(
      Offset(numerator.rect.left + 2, numerator.rect.center.dy),
    );
    final end = renderBox.localToGlobal(
      Offset(denominator.rect.right - 2, denominator.rect.center.dy),
    );

    await tester.dragFrom(start, end - start);

    check(reported).isNotNull;
    final normalized = reported!.normalized(document);
    check(normalized.base).equals(MathPosition(offset: 0));
    check(normalized.extent).equals(MathPosition(offset: 1));
    check(normalized.base.slotPath).isEmpty;

    // Structures are untagged, so the normalized selection is painted via
    // every tagged atom the fraction contains (numerator and denominator).
    final rects = renderBox.hitMap.selectionRects(reported!);
    check(rects).isNotEmpty;
    final atoms = renderBox.hitMap.hitBoxes
        .where((hit) => !hit.ref.isRoot && hit.ref.slotIndex == null)
        .toList();
    check(atoms.length).equals(4);
    for (final atom in atoms) {
      check(
        rects.any(
          (rect) =>
              rect.left <= atom.rect.left + 1e-6 &&
              rect.top <= atom.rect.top + 1e-6 &&
              rect.right >= atom.rect.right - 1e-6 &&
              rect.bottom >= atom.rect.bottom - 1e-6,
        ),
      ).isTrue;
    }
  });
}
