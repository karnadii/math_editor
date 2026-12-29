/// Deterministic, measurement-driven line breaking.
library;

/// Greedily partitions measured items into half-open line ranges.
///
/// [itemWidths] and [canBreakAfter] are parallel lists in visual order. A line
/// may end after item `i` only when `canBreakAfter[i]` is true; the final flag
/// is harmless because no following item needs a break. Each returned record
/// covers `[start, end)` item indices, and the ranges collectively cover every
/// input item exactly once.
///
/// The breaker packs as many items as fit within [maxWidth]. When a line
/// overflows, it ends at the permitted boundary in that line with the lowest
/// score `slack + penaltyWeight * penalty`, where `slack` is the unused width
/// of the resulting line. A penalty step is therefore worth
/// [penaltyWeight] width units: a nicer break is taken only while it does not
/// leave too much of the line empty. Equal scores prefer the lower penalty, and
/// equal penalties the latest boundary. [penalties] is parallel to
/// [itemWidths] and defaults to zero for every item; with zero penalties (or
/// [penaltyWeight] 0) the plain greedy last-break behavior is reproduced
/// exactly. A zero-width boundary is never used because it would create an
/// empty line.
///
/// When no visible boundary fits, the first later permitted boundary ends the
/// overwide run, so the remaining items stay wrappable instead of being merged
/// into one unbounded line. An unbreakable overwide run stays intact on one
/// overflowing line, including an overwide first item.
///
/// [epsilon] absorbs floating-point measurement noise when testing a fit.
///
/// This is O(n) auxiliary space. Time is linear in the items plus, at each
/// overflow, one scan of the distinct penalty classes on the current line
/// (six classes arrive from `SoftWrapMarker`); every item joins a line once.
/// It does not measure, lay out, or mutate anything. Throws an
/// [ArgumentError] unless the lists have equal lengths and every width,
/// penalty, [maxWidth], [penaltyWeight], and [epsilon] is finite and
/// non-negative.
List<({int start, int end})> computeLineRanges({
  required List<double> itemWidths,
  required List<bool> canBreakAfter,
  required double maxWidth,
  List<int>? penalties,
  double penaltyWeight = 1.0,
  double epsilon = 1e-9,
}) {
  if (itemWidths.length != canBreakAfter.length) {
    throw ArgumentError.value(
      canBreakAfter.length,
      'canBreakAfter',
      'must match itemWidths length ${itemWidths.length}',
    );
  }
  if (penalties != null && penalties.length != itemWidths.length) {
    throw ArgumentError.value(
      penalties.length,
      'penalties',
      'must match itemWidths length ${itemWidths.length}',
    );
  }
  if (!maxWidth.isFinite || maxWidth < 0) {
    throw ArgumentError.value(maxWidth, 'maxWidth', 'must be finite and >= 0');
  }
  if (!penaltyWeight.isFinite || penaltyWeight < 0) {
    throw ArgumentError.value(
      penaltyWeight,
      'penaltyWeight',
      'must be finite and >= 0',
    );
  }
  if (!epsilon.isFinite || epsilon < 0) {
    throw ArgumentError.value(epsilon, 'epsilon', 'must be finite and >= 0');
  }

  final count = itemWidths.length;
  if (count == 0) return <({int start, int end})>[];

  // Prefix sums make every candidate line width O(1), including the width of
  // the items reconsidered after an early penalty break.
  final sums = List<double>.filled(count + 1, 0);
  for (var i = 0; i < count; i++) {
    final width = itemWidths[i];
    if (!width.isFinite || width < 0) {
      throw ArgumentError.value(
        width,
        'itemWidths[$i]',
        'must be finite and >= 0',
      );
    }
    if (penalties != null && penalties[i] < 0) {
      throw ArgumentError.value(
        penalties[i],
        'penalties[$i]',
        'must be non-negative',
      );
    }
    sums[i + 1] = sums[i] + width;
  }

  var start = 0;

  // The latest permitted boundary per penalty class in the current line.
  // Entries before `start` are stale and ignored, so no clearing is needed.
  final lastByPenalty = <int, int>{};

  // Lowest `slack + penaltyWeight * penalty` among visible boundaries. Only
  // the latest boundary of each penalty class can win, because it has the
  // smallest slack of its class. Returns null when every candidate would start
  // the line with a zero-width run.
  int? bestCandidate() {
    int? best;
    var bestScore = double.infinity;
    var bestPenalty = 0;
    for (final entry in lastByPenalty.entries) {
      if (entry.value < start) continue;
      if (sums[entry.value + 1] == sums[start]) continue;
      final slack = maxWidth - (sums[entry.value + 1] - sums[start]);
      final score = slack + penaltyWeight * entry.key;
      final better =
          score < bestScore ||
          (score == bestScore &&
              (entry.key < bestPenalty ||
                  (entry.key == bestPenalty && entry.value > best!)));
      if (better) {
        best = entry.value;
        bestScore = score;
        bestPenalty = entry.key;
      }
    }
    return best;
  }

  final ranges = <({int start, int end})>[];
  var i = 0;
  while (i < count) {
    if (sums[i + 1] - sums[start] <= maxWidth + epsilon) {
      if (canBreakAfter[i]) lastByPenalty[penalties?[i] ?? 0] = i;
      i++;
      continue;
    }

    final best = bestCandidate();
    if (best != null) {
      ranges.add((start: start, end: best + 1));
      start = best + 1;
      // The overflowing item belongs to the new line; recheck it against the
      // shorter prefix without rescanning the items already measured.
      continue;
    }
    if (canBreakAfter[i]) {
      // Last resort: no visible boundary fit, so the overwide run ends here
      // and the following items can still wrap.
      ranges.add((start: start, end: i + 1));
      start = i + 1;
      i++;
      continue;
    }
    // No legal break exists yet. Keep accumulating the unbreakable run until
    // a later item permits a break or the input ends.
    i++;
  }

  if (start < count) {
    if (sums[count] == sums[start] && ranges.isNotEmpty) {
      // A final marker/zero-width tail must not create an empty last line.
      final previous = ranges.removeLast();
      ranges.add((start: previous.start, end: count));
    } else {
      ranges.add((start: start, end: count));
    }
  }
  return ranges;
}
