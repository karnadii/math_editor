/// Geometry half of spatial Up/Down navigation.
///
/// Core enumerates the caret positions stacked above or below the current
/// one; this file picks the candidate whose painted x is closest to the
/// current caret's x. It deliberately depends only on `math_editor_core` so
/// `src/render/` keeps its import boundaries.
library;

import 'package:math_editor_core/math_editor_core.dart'
    show MathDocument, MathPosition;
import 'package:math_editor_core/editor_internals.dart' show verticalCandidates;

/// Picks the vertical candidate nearest to [from] along the x axis.
///
/// Calls [verticalCandidates] for [up] relative to [from], then compares each
/// candidate's painted x, supplied by [caretX], against the current caret's
/// x. Ties go to the earlier candidate because the walk uses a strict
/// `<` comparison and core orders rows top to bottom. Returns `null` when
/// core reports no candidates, which is the top/bottom edge of the document.
MathPosition? resolveVerticalTarget({
  required MathDocument document,
  required MathPosition from,
  required bool up,
  required double Function(MathPosition position) caretX,
}) {
  final candidates = verticalCandidates(document, from, up: up);
  if (candidates.isEmpty) return null;

  final fromX = caretX(from);
  var best = candidates.first;
  var bestDistance = (caretX(best) - fromX).abs();
  for (final candidate in candidates.skip(1)) {
    final distance = (caretX(candidate) - fromX).abs();
    if (distance < bestDistance) {
      best = candidate;
      bestDistance = distance;
    }
  }
  return best;
}
