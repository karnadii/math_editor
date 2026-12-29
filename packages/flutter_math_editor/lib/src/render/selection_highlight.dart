/// Turns a [MathSelection] into paintable highlight rects.
///
/// The heavy lifting lives here rather than in `LayoutHitMap` so the hit-map
/// stub stays a one-line delegation: selection
/// changes only repaint, never re-lower or re-layout the box tree.
library;

import 'package:flutter/painting.dart';
import 'package:math_editor_core/math_editor_core.dart';

import 'layout_hit_map.dart';

/// Returns the atom boxes covered by the normalized [selection], merged into
/// non-overlapping horizontal runs suitable for painting.
///
/// The caller normalizes once before computing or caching geometry. Structures
/// are not tagged in the box tree, so a covered structure is painted
/// via the tagged atoms it contains. "Caret order" is core's canonical linear
/// traversal, obtained by repeatedly calling [moveRight] from the document
/// start.
List<Rect> selectionRectsFor(
  MathSelection selection, {
  required List<HitBox> hitBoxes,
  required Map<MathPosition, int> caretIndex,
}) {
  if (selection.isCollapsed) return const <Rect>[];

  // The position→index map is built once per layout by LayoutHitMap; looking
  // up a caret is now O(1) instead of a linear scan per box.
  final baseIndex = caretIndex[selection.base];
  final extentIndex = caretIndex[selection.extent];
  if (baseIndex == null || extentIndex == null) return const <Rect>[];
  final start = baseIndex < extentIndex ? baseIndex : extentIndex;
  final end = baseIndex < extentIndex ? extentIndex : baseIndex;

  final covered = <HitBox>[];
  final others = <HitBox>[];
  for (final box in hitBoxes) {
    if (box.ref.isRoot || box.ref.slotIndex != null) continue;
    final boxIndex = caretIndex[box.position];
    if (boxIndex == null || boxIndex + 1 >= caretIndex.length) continue;
    // The box occupies the caret interval [boxIndex, boxIndex + 1].
    final isCovered = boxIndex >= start && boxIndex + 1 <= end;
    (isCovered ? covered : others).add(box);
  }

  // Only text in both directions can put an uncovered letter between two
  // covered ones, as in `abc שלום` with the `c` and the `ש` selected.
  if (!covered.any((box) => box.rtl)) others.clear();
  return _unionIntoRuns(covered, others);
}

/// Paints [rects] as a translucent highlight using [color].
void paintSelectionHighlight(
  Canvas canvas,
  List<Rect> rects, {
  required Color color,
}) {
  if (rects.isEmpty) return;
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.fill;
  for (final rect in rects) {
    canvas.drawRect(rect, paint);
  }
}

/// Groups boxes by explicit visual line and baseline row.
///
/// Baseline equality alone is not a visual-line identity: distinct wrapped
/// lines can share a baseline. The layout pass supplies [HitBox.line], while
/// the baseline keeps structured rows within one line (fractions, matrices,
/// scripts) in their existing separate highlight runs. A run also ends where
/// one of [others], the boxes outside the selection, lies in the way.
List<Rect> _unionIntoRuns(List<HitBox> boxes, List<HitBox> others) {
  if (boxes.isEmpty) return const <Rect>[];

  const tolerance = 1.0;
  final sorted = List<HitBox>.from(boxes)
    ..sort((a, b) {
      final line = a.line.compareTo(b.line);
      if (line != 0) return line;
      final baseline = a.baselineY.compareTo(b.baselineY);
      return baseline != 0 ? baseline : a.rect.left.compareTo(b.rect.left);
    });

  bool isDivided(Rect run, HitBox box) => others.any(
    (other) =>
        other.line == box.line &&
        (other.baselineY - box.baselineY).abs() <= tolerance &&
        other.rect.center.dx > run.right &&
        other.rect.center.dx < box.rect.left,
  );

  final runs = <Rect>[];
  var line = sorted.first.line;
  var baseline = sorted.first.baselineY;
  var run = sorted.first.rect;
  for (var i = 1; i < sorted.length; i++) {
    final box = sorted[i];
    if (box.line == line &&
        (box.baselineY - baseline).abs() <= tolerance &&
        !isDivided(run, box)) {
      run = run.expandToInclude(box.rect);
    } else {
      runs.add(run);
      line = box.line;
      baseline = box.baselineY;
      run = box.rect;
    }
  }
  runs.add(run);
  return List<Rect>.unmodifiable(runs);
}
