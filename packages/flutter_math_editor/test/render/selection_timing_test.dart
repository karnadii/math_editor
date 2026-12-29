import 'dart:collection';
import 'dart:math' as math;

import 'package:checks/checks.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_math_editor/src/render/layout_hit_map.dart';
import 'package:flutter_math_editor/src/render/selection_highlight.dart';
import 'package:math_editor_core/src/selection/traversal.dart';
import 'package:math_editor_core/editor_internals.dart' show SourceRef;
import 'package:math_editor_core/math_editor_core.dart'
    show
        MathDocument,
        MathPosition,
        MathSelection,
        MathSlot,
        SymbolKind,
        SymbolNode;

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

List<MathPosition> _caretOrder(MathDocument document) {
  final order = <MathPosition>[];
  var cursor = MathPosition(offset: 0);
  while (true) {
    order.add(cursor);
    final next = moveRight(document, cursor);
    if (next == cursor) break;
    cursor = next;
  }
  return order;
}

final class _CountingCaretIndex extends MapBase<MathPosition, int> {
  _CountingCaretIndex(this._delegate);

  final Map<MathPosition, int> _delegate;
  int lookups = 0;

  @override
  int? operator [](Object? key) {
    lookups++;
    return _delegate[key];
  }

  @override
  void operator []=(MathPosition key, int value) => _delegate[key] = value;

  @override
  void clear() => _delegate.clear();

  @override
  Iterable<MathPosition> get keys => _delegate.keys;

  @override
  int? remove(Object? key) => _delegate.remove(key);
}

List<Rect> _slowRects(
  MathSelection selection, {
  required MathDocument document,
  required List<HitBox> hitBoxes,
}) {
  final normalized = selection.normalized(document);
  if (normalized.isCollapsed) return const <Rect>[];
  final order = _caretOrder(document);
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

void main() {
  test('selection rects agree with the original algorithm', () {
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
        final selection = MathSelection(
          base: MathPosition(offset: random.nextInt(count + 1)),
          extent: MathPosition(offset: random.nextInt(count + 1)),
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

  // Wall-clock ratios flake when the shared runner is busy. The removed
  // quadratic path searched/rebuilt caret order for every hit box; counting
  // index lookups directly proves the new path does one lookup per atom.
  test('a new full selection uses one caret-index lookup per atom', () {
    for (final count in <int>[200, 400]) {
      final document = _document(count);
      final boxes = _hitBoxes(document);
      final order = _caretOrder(document);
      final index = _CountingCaretIndex(<MathPosition, int>{
        for (var i = 0; i < order.length; i++) order[i]: i,
      });
      final selection = MathSelection(
        base: MathPosition(offset: 0),
        extent: MathPosition(offset: count),
      );

      final rects = selectionRectsFor(
        selection,
        hitBoxes: boxes,
        caretIndex: index,
      );

      check(rects.single).equals(Rect.fromLTRB(0, 0, count * 10.0 - 2, 20));
      check(
        index.lookups,
        because: '$count atoms required ${index.lookups} caret lookups',
      ).equals(count + 2);
    }
  });
}
