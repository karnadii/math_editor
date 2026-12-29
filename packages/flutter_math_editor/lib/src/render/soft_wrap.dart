/// Root-only, measurement-driven soft-wrap layout.
///
/// The immutable lowered box tree remains owned by the field. This helper only
/// partitions its horizontal root children at reserved marker spans and builds
/// thin synthetic [HBoxNode]/[VListNode] wrappers; every original child and subtree is
/// reused by identity. Nested editable slots are never wrap containers.
library;

import 'package:flutter/painting.dart' show Rect;
import 'package:flutter/widgets.dart' show BuildContext, InheritedWidget;
import 'package:katex_layout/katex_layout.dart';
import 'package:math_editor_core/editor_internals.dart'
    show SoftWrapMarker, computeLineRanges;
import 'package:meta/meta.dart' show immutable;

/// Internal inherited source of the available formula width.
///
/// A field can wrap its formula once and let descendants inherit width changes.
/// An explicit `RenderMathEditable.viewportWidth` takes precedence over this
/// scope. The scope does not enable wrapping by itself.
final class SoftWrapViewportScope extends InheritedWidget {
  /// Creates a scope that supplies [viewportWidth] to descendant formulas.
  const SoftWrapViewportScope({
    super.key,
    required this.viewportWidth,
    required super.child,
  }) : assert(viewportWidth >= 0);

  /// The available formula width in logical pixels.
  final double viewportWidth;

  /// Returns the inherited width, or `null` when no scope is present.
  static double? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<SoftWrapViewportScope>()
      ?.viewportWidth;

  @override
  bool updateShouldNotify(SoftWrapViewportScope oldWidget) =>
      viewportWidth != oldWidget.viewportWidth;
}

/// Geometry of one visual line in logical pixels.
@immutable
final class SoftWrapLine {
  /// Creates line [index] from its horizontal [box] and baseline.
  const SoftWrapLine({
    required this.index,
    required this.box,
    required this.rect,
    required this.baselineY,
  });

  /// Zero-based visual line index.
  final int index;

  /// The synthetic horizontal box containing original root subtrees.
  final HBoxNode box;

  /// The line's painted content extent in render-local coordinates.
  final Rect rect;

  /// Distance from the wrapped root's top to this line's baseline.
  final double baselineY;
}

/// Result of applying the root-only wrap policy to a lowered box tree.
@immutable
final class SoftWrapLayout {
  /// Creates a layout result. All collections are treated as immutable.
  const SoftWrapLayout({
    required this.root,
    required this.lines,
    required this.nodeLines,
    required this.rootLineStarts,
    required this.wrapped,
  });

  /// The tree to paint. This is [root] itself when wrapping was bypassed.
  final BoxNode root;

  /// Visual lines in top-to-bottom order.
  final List<SoftWrapLine> lines;

  /// Visual-line container identity to line index.
  ///
  /// The render-plan builder uses this small side channel instead of adding
  /// source tags or mutating any box node. Descendants inherit their line
  /// container's index during the single paint-plan traversal.
  final Map<BoxNode, int> nodeLines;

  /// Root AST offsets at which each visual line begins.
  ///
  /// A boundary caret has affinity to the following line. The final document
  /// caret is assigned to the last line by the hit map.
  final List<int> rootLineStarts;

  /// Whether reserved markers were partitioned into synthetic line wrappers.
  final bool wrapped;
}

/// The vertical gap between wrapped lines, in em.
const double softWrapLineGapEm = 0.25;

/// Applies the root-only wrapping policy.
///
/// [viewportWidth] is the available logical-pixel width. When null, the natural
/// root width is used, so reserved markers are still consumed but no additional
/// line breaks are introduced. Non-horizontal roots and roots already stacked
/// by explicit raw `\\` line breaks bypass wrapping unchanged.
///
/// When [breakPenalties] is true (the default), each marker's penalty orders
/// the break opportunities: relations beat binary operators, which beat
/// punctuation, and ordinary groups come last. Set it to false for the
/// uniform greedy wrapping of earlier versions.
///
/// Throws an [ArgumentError] for a non-positive/non-finite [fontSize] or a
/// negative/non-finite [viewportWidth].
SoftWrapLayout layoutSoftWrap({
  required BoxNode root,
  required double fontSize,
  double? viewportWidth,
  bool breakPenalties = true,
}) {
  if (!fontSize.isFinite || fontSize <= 0) {
    throw ArgumentError.value(fontSize, 'fontSize', 'must be finite and > 0');
  }
  if (viewportWidth != null && (!viewportWidth.isFinite || viewportWidth < 0)) {
    throw ArgumentError.value(
      viewportWidth,
      'viewportWidth',
      'must be finite and >= 0',
    );
  }

  final explicit = _explicitLinePositions(root);
  if (explicit != null) {
    return _bypassExplicitLines(root, explicit, fontSize);
  }

  final children = switch (root) {
    SpanNode(:final children) => children,
    HBoxNode(:final children) => children,
    _ => null,
  };
  if (children == null || !children.any(_isMarkerSpan)) {
    return _singleLine(root, fontSize);
  }

  final segments = _partition(children);
  if (segments.isEmpty) {
    return _singleLine(root, fontSize);
  }

  final widths = <double>[
    for (final segment in segments)
      segment.boxes.fold<double>(0, (sum, box) => sum + box.width),
  ];
  // Box dimensions are em; the viewport contract is logical pixels.
  final maxWidth = viewportWidth == null
      ? root.width
      : viewportWidth / fontSize;
  final ranges = computeLineRanges(
    itemWidths: widths,
    canBreakAfter: List<bool>.filled(widths.length, true),
    penalties: breakPenalties
        ? <int>[
            for (var i = 0; i + 1 < segments.length; i++)
              segments[i + 1].penalty,
            if (segments.isNotEmpty) 0,
          ]
        : null,
    maxWidth: maxWidth,
  );

  final lineBoxes = <HBoxNode>[
    for (final range in ranges)
      HBoxNode(<BoxNode>[
        for (var i = range.start; i < range.end; i++) ...segments[i].boxes,
      ]),
  ];
  final vlist = _stackLines(lineBoxes);
  final widestLine = lineBoxes.fold<double>(
    0,
    (width, line) => line.width > width ? line.width : width,
  );
  final formulaWidth = maxWidth > widestLine ? maxWidth : widestLine;
  final padding = formulaWidth - vlist.width;
  final padded = HBoxNode(<BoxNode>[vlist, if (padding > 0) KernNode(padding)]);
  final wrappedRoot = switch (root) {
    SpanNode(
      :final color,
      :final classes,
      :final sizeMultiplier,
      :final sourceId,
    ) =>
      SpanNode(
        <BoxNode>[padded],
        color: color,
        classes: classes,
        sizeMultiplier: sizeMultiplier,
        sourceId: sourceId,
      ),
    HBoxNode() => padded,
    _ => throw StateError('unreachable'),
  };

  final lines = <SoftWrapLine>[
    for (var i = 0; i < lineBoxes.length; i++)
      SoftWrapLine(
        index: i,
        box: lineBoxes[i],
        baselineY: (vlist.height + vlist.positions[i].shift) * fontSize,
        rect: Rect.fromLTWH(
          0,
          (vlist.height + vlist.positions[i].shift - lineBoxes[i].height) *
              fontSize,
          lineBoxes[i].width * fontSize,
          (lineBoxes[i].height + lineBoxes[i].depth) * fontSize,
        ),
      ),
  ];

  return SoftWrapLayout(
    root: wrappedRoot,
    lines: List<SoftWrapLine>.unmodifiable(lines),
    nodeLines: Map<BoxNode, int>.unmodifiable(<BoxNode, int>{
      for (final line in lines) line.box: line.index,
    }),
    rootLineStarts: List<int>.unmodifiable(<int>[
      for (var i = 0; i < ranges.length; i++)
        segments[ranges[i].start].rootOffset ?? 0,
    ]),
    wrapped: true,
  );
}

/// Returns whether [node] is a reserved marker span, including malformed ids.
bool isSoftWrapMarkerSpan(BoxNode node) =>
    node is SpanNode &&
    node.sourceId is String &&
    SoftWrapMarker.isReservedSourceId(node.sourceId! as String);

bool _isMarkerSpan(BoxNode node) => isSoftWrapMarkerSpan(node);

final class _Segment {
  const _Segment(this.boxes, this.rootOffset, this.penalty);

  final List<BoxNode> boxes;
  final int? rootOffset;

  /// Penalty carried by the marker before this segment (0 for the first).
  final int penalty;
}

List<_Segment> _partition(List<BoxNode> children) {
  final segments = <_Segment>[];
  var boxes = <BoxNode>[];
  var rootOffset = 0;
  var pendingOffset = 0;
  var pendingPenalty = 0;
  for (final child in children) {
    if (_isMarkerSpan(child)) {
      if (boxes.isNotEmpty) {
        segments.add(_Segment(boxes, rootOffset, pendingPenalty));
        boxes = <BoxNode>[];
      }
      final id = (child as SpanNode).sourceId! as String;
      pendingOffset = SoftWrapMarker.parseBoundaryIndex(id) ?? pendingOffset;
      pendingPenalty = SoftWrapMarker.parsePenalty(id) ?? pendingPenalty;
      rootOffset = pendingOffset;
    } else {
      boxes.add(child);
    }
  }
  if (boxes.isNotEmpty) {
    segments.add(_Segment(boxes, rootOffset, pendingPenalty));
  }
  return segments;
}

VListNode _stackLines(List<HBoxNode> lines) {
  final children = <VListChild>[VListChild.elem(lines.first)];
  var shift = 0.0;
  for (var i = 1; i < lines.length; i++) {
    shift += lines[i - 1].depth + lines[i].height + softWrapLineGapEm;
    children.add(VListChild.elem(lines[i], shift: shift));
  }
  return VListNode(
    positionType: VListPositionType.individualShift,
    children: children,
  );
}

SoftWrapLayout _singleLine(BoxNode root, double fontSize) {
  final line = HBoxNode(<BoxNode>[root]);
  return SoftWrapLayout(
    root: root,
    lines: List<SoftWrapLine>.unmodifiable(<SoftWrapLine>[
      SoftWrapLine(
        index: 0,
        box: line,
        baselineY: root.height * fontSize,
        rect: Rect.fromLTWH(
          0,
          0,
          root.width * fontSize,
          (root.height + root.depth) * fontSize,
        ),
      ),
    ]),
    nodeLines: Map<BoxNode, int>.unmodifiable(<BoxNode, int>{root: 0}),
    rootLineStarts: const <int>[0],
    wrapped: false,
  );
}

/// Recognizes only the root line stack produced for explicit raw line breaks.
///
/// A plain fraction also lowers to a root span containing a VListNode, but its
/// positioned children are numerator/denominator rows rather than `katex-html`
/// line spans, so it must remain one atomic root group.
List<VListPosition>? _explicitLinePositions(BoxNode root) {
  final VListNode vlist;
  if (root is VListNode) {
    vlist = root;
  } else if (root is SpanNode &&
      root.children.length == 1 &&
      root.children.single is VListNode) {
    vlist = root.children.single as VListNode;
  } else {
    return null;
  }
  if (vlist.positions.isEmpty) return null;
  if (root is! VListNode &&
      !vlist.positions.every(
        (position) =>
            position.box is SpanNode &&
            (position.box as SpanNode).classes.contains('katex-html'),
      )) {
    return null;
  }
  return vlist.positions;
}

SoftWrapLayout _bypassExplicitLines(
  BoxNode root,
  List<VListPosition> positions,
  double fontSize,
) {
  final lines = <SoftWrapLine>[
    for (var i = 0; i < positions.length; i++)
      SoftWrapLine(
        index: i,
        box: HBoxNode(<BoxNode>[positions[i].box]),
        baselineY: (root.height + positions[i].shift) * fontSize,
        rect: Rect.fromLTWH(
          0,
          (root.height + positions[i].shift - positions[i].box.height) *
              fontSize,
          positions[i].box.width * fontSize,
          (positions[i].box.height + positions[i].box.depth) * fontSize,
        ),
      ),
  ];
  return SoftWrapLayout(
    root: root,
    lines: List<SoftWrapLine>.unmodifiable(lines),
    // These are the actual boxes visited under the explicit root VListNode. The
    // synthetic HBoxNodes in [lines] only describe geometry and are never painted.
    nodeLines: Map<BoxNode, int>.unmodifiable(<BoxNode, int>{
      for (var i = 0; i < positions.length; i++) positions[i].box: i,
    }),
    rootLineStarts: const <int>[0],
    wrapped: false,
  );
}
