/// Spatial index built while `RenderMathEditable` lays out a box tree.
///
/// Maps painted boxes back to the AST locations that produced them.
///
/// Every caret position gets a real rect
/// derived from the extent of the adjacent child and the line box of its slot.
/// The table is built once per layout; [caretRect] is a single map lookup so a
/// caret blink or paint does no allocation.
library;

import 'package:flutter/painting.dart';
import 'package:math_editor_core/editor_internals.dart' show SourceRef;
import 'package:math_editor_core/math_editor_core.dart';
import 'package:meta/meta.dart';

import 'painted_shape.dart' show PaintedShape;
import 'selection_highlight.dart';
import 'soft_wrap.dart' show SoftWrapLine;
import 'vertical_resolver.dart';

/// A painted box's frame in the side-channel box tree.
///
/// Built once per layout by `RenderMathEditableBox`. [refs] is filled
/// bottom-up from tagged spans, so a structure's extent can be recovered as
/// the highest frame whose tagged descendants belong to that structure alone.
/// The box tree itself is never re-walked for a caret lookup or paint.
final class BoxFrame {
  /// Creates a frame for [rect] with [parent] as its enclosing frame.
  BoxFrame({
    required this.rect,
    required this.parent,
    this.scale = 1.0,
    this.line = 0,
    this.stopStructureClimb = false,
  });

  /// The real painted rect of this box, in local coordinates.
  final Rect rect;

  /// The enclosing frame, or `null` for the root box.
  final BoxFrame? parent;

  /// Effective font scale factor for this frame's subtree.
  final double scale;

  /// Explicit visual line containing this frame.
  final int line;

  /// Whether structure-extent recovery must stop below this frame.
  final bool stopStructureClimb;

  /// Source refs carried by tagged spans in this frame's subtree.
  final Set<SourceRef> refs = <SourceRef>{};
}

/// A painted atom's rect, mapped back to an AST location.
@immutable
final class HitBox {
  /// Creates a hit box.
  const HitBox({
    required this.rect,
    required this.ref,
    required this.position,
    required this.baselineY,
    this.line = 0,
    this.rtl = false,
  });

  /// Logical pixels, in the render object's local coordinates.
  final Rect rect;

  /// The source tag carried by the box tree span.
  final SourceRef ref;

  /// Caret position just before this atom.
  final MathPosition position;

  /// The baseline of this box, in local y pixels.
  final double baselineY;

  /// Explicit visual line containing this box.
  final int line;

  /// Whether this is a letter that reads from right to left.
  final bool rtl;

  /// The x of the caret just before this atom.
  double get before => rtl ? rect.right : rect.left;

  /// The x of the caret just after this atom.
  double get after => rtl ? rect.left : rect.right;

  @override
  String toString() => 'HitBox($ref, $position, $rect)';
}

/// A caret position paired with the point it is anchored to.
///
/// Used only by the nearest-position fallback in [LayoutHitMap.resolveTap].
@immutable
class _CaretAnchor {
  const _CaretAnchor(this.position, this.point, this.line);

  /// The caret reached at [point].
  final MathPosition position;

  /// The local point representing this caret (its rect's centre).
  final Offset point;

  /// The visual line containing the anchor point.
  final int line;
}

/// A stable key for a slot path, built once per layout.
String _pathKey(List<SlotSegment> path) =>
    path.map((segment) => '${segment.nodeId}/${segment.slotIndex}').join(';');

/// A one-shot walk of the AST that records every slot and caret position.
///
/// Kept local so the render layer needs no new core export; the traversal is
/// identical to `allCaretPositions` in `math_editor_core`.
final class _CaretTree {
  _CaretTree(MathDocument document) {
    void walk(
      MathSlot slot,
      List<SlotSegment> path, {
      String? parentStructure,
    }) {
      final key = _pathKey(path);
      slots[key] = slot;
      paths[key] = path;
      for (var offset = 0; offset <= slot.length; offset++) {
        order.add(MathPosition(slotPath: path, offset: offset));
        if (offset >= slot.length) continue;
        final child = slot.children[offset];
        // Scripts are sibling atoms: their script glyph is tagged,
        // so the ordinary tagged extent is already exact. Only structures
        // whose shell lies outside any tagged box need the side channel.
        if (child is ScriptNode) scripts.add(child.id);
        final isStructure = child.slots.isNotEmpty && child is! ScriptNode;
        if (isStructure) {
          structures.add(child.id);
          structureParents[child.id] = parentStructure;
        }
        for (var i = 0; i < child.slots.length; i++) {
          walk(child.slots[i], <SlotSegment>[
            ...path,
            SlotSegment(child.id, i),
          ], parentStructure: isStructure ? child.id : parentStructure);
        }
      }
    }

    walk(document.root, const <SlotSegment>[]);
    _collectRefs(document.root, null, 0, const <String>[]);
  }

  /// Collects every source ref owned by each node's subtree.
  void _collectRefs(
    MathSlot slot,
    String? ownerId,
    int slotIndex,
    List<String> ancestors,
  ) {
    void addRef(SourceRef ref, String id) {
      for (final ancestor in ancestors) {
        nodeRefs.putIfAbsent(ancestor, () => <SourceRef>{}).add(ref);
      }
      nodeRefs.putIfAbsent(id, () => <SourceRef>{}).add(ref);
    }

    if (slot.isEmpty) {
      if (ownerId != null) addRef(SourceRef.slot(ownerId, slotIndex), ownerId);
      return;
    }
    for (final child in slot.children) {
      // Structures have no atom tag of their own; only plain atoms do.
      if (child.slots.isEmpty) addRef(SourceRef.atom(child.id), child.id);
      for (var i = 0; i < child.slots.length; i++) {
        _collectRefs(child.slots[i], child.id, i, <String>[
          ...ancestors,
          child.id,
        ]);
      }
    }
  }

  /// Every caret in traversal order.
  final List<MathPosition> order = <MathPosition>[];

  /// The slot addressed by each path key.
  final Map<String, MathSlot> slots = <String, MathSlot>{};

  /// The path segments behind each key (for placeholder lookup).
  final Map<String, List<SlotSegment>> paths = <String, List<SlotSegment>>{};

  /// Ids of nodes that own at least one editable slot (structures).
  final Set<String> structures = <String>{};

  /// Script siblings, whose glyph tags live in their superscript/subscript.
  final Set<String> scripts = <String>{};

  /// The nearest enclosing structure for each structure, excluding scripts.
  final Map<String, String?> structureParents = <String, String?>{};

  /// All source refs carried by each node's subtree.
  final Map<String, Set<SourceRef>> nodeRefs = <String, Set<SourceRef>>{};
}

/// Spatial index over the boxes painted by a single layout pass.
///
/// Built by `RenderMathEditable.performLayout()` in the same traversal that
/// produces the paint plan, so no second walk of the box tree is needed.
final class LayoutHitMap {
  /// Creates a hit map from the boxes collected during layout.
  ///
  /// [rootCaretRect] is the fallback for a position with no painted geometry;
  /// in a real document only an empty slot leaves a caret without a line box.
  /// [document] is the AST the boxes were lowered from; it supplies slot
  /// boundaries and child extents for carets that have no tagged atom of
  /// their own (the structure case).
  LayoutHitMap({
    required this.hitBoxes,
    required Map<SourceRef, Rect> placeholderRects,
    required this.rootCaretRect,
    MathDocument? document,
    this._rootBoxRect,
    this._frames = const <SourceRef, BoxFrame>{},
    List<PaintedShape> paintedShapes = const <PaintedShape>[],
    List<SoftWrapLine> lines = const <SoftWrapLine>[],
    List<int> rootLineStarts = const <int>[0],
  }) : _placeholderRects = Map<SourceRef, Rect>.unmodifiable(placeholderRects),
       document = document ?? const MathDocument(),
       _paintedShapes = List<PaintedShape>.unmodifiable(paintedShapes),
       lines = List<SoftWrapLine>.unmodifiable(lines),
       rootLineStarts = _normalizeRootLineStarts(rootLineStarts) {
    _build();
  }

  /// Tagged box frames from the layout pass, keyed by source ref.
  final Map<SourceRef, BoxFrame> _frames;

  /// Actual painted leaf shapes in paint order, including untagged glyphs,
  /// rules, SVG paths, images, and enclosure decorations. Used only to
  /// disambiguate overlapping explicit lines.
  final List<PaintedShape> _paintedShapes;

  /// Explicit visual lines from the wrap layout, in top-to-bottom order.
  final List<SoftWrapLine> lines;

  /// Root AST offsets at which visual lines begin.
  final List<int> rootLineStarts;

  /// Real painted extents of structures, keyed by AST node id.
  late final Map<String, Rect> _structureRects;

  /// Visual line containing each atomic structure.
  late final Map<String, int> _structureLines;

  /// Recovered extents for script siblings, keyed by the script node id.
  late final Map<String, Rect> _scriptRects;

  /// The root box's real laid-out rect, including any visual shell.
  ///
  /// The carets at the two ends of the root slot sit at this box's edges,
  /// not at the union of the content atoms it contains: a trailing matrix's
  /// closing bracket, a `\right)` fence or a radical's vinculum all lie
  /// outside the tagged content. Inner carets keep
  /// the extent of the content.
  final Rect? _rootBoxRect;

  /// Builds the real painted extent of every structure from the box frames.
  ///
  /// A structure's tagged atoms/slots identify the frames that contain its
  /// content. Their lowest common ancestor is the smallest box that holds the
  /// whole structure; climbing while the parent still holds only this
  /// structure's refs includes its visual shell (delimiters, matrix brackets,
  /// radical sign, big-op glyph, italic correction). No lowering change and no
  /// new source tag is involved, so every source-id assertion stays valid.
  ///
  /// The climb stops at the enclosing structure's content frame. Without that
  /// ceiling, an only child has exactly its ancestors' refs and climbs through
  /// every shell up to the root.
  void _buildStructureRects(_CaretTree tree) {
    for (final entry in _frames.entries) {
      var frame = entry.value;
      while (frame.parent != null) {
        frame.refs.add(entry.key);
        frame = frame.parent!;
      }
    }
    final taggedByStructure = <String, Set<SourceRef>>{};
    final commonFrames = <String, BoxFrame>{};
    for (final id in tree.structures) {
      final refs = tree.nodeRefs[id];
      if (refs == null || refs.isEmpty) continue;
      // Some atoms (e.g. prime runs in a script) lower without their own tag;
      // only refs with a real span can anchor an extent.
      final taggedRefs = refs.where(_frames.containsKey).toSet();
      taggedByStructure[id] = taggedRefs;
      BoxFrame? common;
      for (final ref in taggedRefs) {
        final frame = _frames[ref]!;
        common = common == null ? frame : _commonAncestor(common, frame);
      }
      if (common != null) commonFrames[id] = common;
    }

    BoxFrame? ceilingFor(String id) {
      var parent = tree.structureParents[id];
      while (parent != null) {
        final frame = commonFrames[parent];
        if (frame != null) return frame;
        parent = tree.structureParents[parent];
      }
      return null;
    }

    final result = <String, Rect>{};
    final structureLines = <String, int>{};
    for (final entry in commonFrames.entries) {
      final ceiling = ceilingFor(entry.key);
      var chosen = entry.value;
      while (chosen != ceiling &&
          chosen.parent != null &&
          chosen.parent != ceiling &&
          !chosen.parent!.stopStructureClimb &&
          _sameRefs(chosen.parent!.refs, taggedByStructure[entry.key]!)) {
        chosen = chosen.parent!;
      }
      result[entry.key] = chosen.rect;
      structureLines[entry.key] = chosen.line;
    }
    _structureRects = Map<String, Rect>.unmodifiable(result);
    _structureLines = Map<String, int>.unmodifiable(structureLines);

    final scripts = <String, Rect>{};
    for (final id in tree.scripts) {
      Rect? rect;
      for (final ref in tree.nodeRefs[id] ?? const <SourceRef>{}) {
        final span = _frames[ref]?.rect ?? _placeholderRects[ref];
        if (span == null) continue;
        rect = rect == null ? span : rect.expandToInclude(span);
      }
      if (rect != null) scripts[id] = rect;
    }
    _scriptRects = Map<String, Rect>.unmodifiable(scripts);
  }

  /// The deepest frame that contains both [a] and [b].
  BoxFrame? _commonAncestor(BoxFrame a, BoxFrame b) {
    final ancestors = <BoxFrame>{};
    var frame = a;
    while (true) {
      ancestors.add(frame);
      final parent = frame.parent;
      if (parent == null) break;
      frame = parent;
    }
    frame = b;
    while (!ancestors.contains(frame)) {
      final parent = frame.parent;
      if (parent == null) return null;
      frame = parent;
    }
    return frame;
  }

  bool _sameRefs(Set<SourceRef> a, Set<SourceRef> b) {
    if (a.length != b.length) return false;
    return a.every(b.contains);
  }

  /// Builds the caret rect table once per layout.
  void _build() {
    final tree = _CaretTree(document);
    _buildStructureRects(tree);
    final order = tree.order;
    for (var i = 0; i < order.length; i++) {
      _caretIndex[order[i]] = i;
      if (i + 1 < order.length) _next[order[i]] = order[i + 1];
    }

    // Extents are line-specific: a wrapped root slot must never union boxes
    // from different visual lines into one giant caret line box.
    final extents = <String, Map<int, Rect>>{};
    final slotBoxes = <String, Map<int, Rect>>{};
    final explicit = <MathPosition, Rect>{};
    final explicitLines = <MathPosition, int>{};
    final rtlLetters = <MathPosition, HitBox>{};
    final placeholderLines = <SourceRef, int>{};

    void union(Map<int, Rect> map, int line, Rect rect) {
      final previous = map[line];
      map[line] = previous == null ? rect : previous.expandToInclude(rect);
    }

    void unionExtent(String id, int line, Rect rect) {
      union(extents.putIfAbsent(id, () => <int, Rect>{}), line, rect);
    }

    for (final box in hitBoxes) {
      explicit.putIfAbsent(box.position, () => box.rect);
      explicitLines.putIfAbsent(box.position, () => box.line);
      if (box.rtl) rtlLetters.putIfAbsent(box.position, () => box);
      if (box.position.slotPath.isEmpty) {
        _rootOffsetLines.putIfAbsent(box.position.offset, () => box.line);
      }
      union(
        slotBoxes.putIfAbsent(
          _pathKey(box.position.slotPath),
          () => <int, Rect>{},
        ),
        box.line,
        box.rect,
      );
      for (final segment in box.position.slotPath) {
        unionExtent(segment.nodeId, box.line, box.rect);
      }
      if (!box.ref.isRoot) unionExtent(box.ref.nodeId, box.line, box.rect);
      if (box.ref.isRoot || box.ref.slotIndex != null) {
        placeholderLines[box.ref] = box.line;
      }
    }

    final lineBoxes = <String, Map<int, Rect>>{};
    for (final entry in tree.slots.entries) {
      final key = entry.key;
      final path = tree.paths[key]!;
      final slot = entry.value;
      final boxes = <int, Rect>{};
      if (path.isEmpty && lines.length > 1) {
        for (final line in lines) {
          boxes[line.index] = line.rect;
        }
      } else {
        final direct = slotBoxes[key];
        if (direct != null) boxes.addAll(direct);
        final placeholder = path.isEmpty
            ? _placeholderRects[SourceRef.root]
            : _placeholderRects[SourceRef.slot(
                path.last.nodeId,
                path.last.slotIndex,
              )];
        if (placeholder != null) {
          final line =
              placeholderLines[path.isEmpty
                  ? SourceRef.root
                  : SourceRef.slot(path.last.nodeId, path.last.slotIndex)] ??
              0;
          union(boxes, line, placeholder);
        }
        // A structure child has no direct box in this slot; its subtree extent
        // supplies the slot's line box instead. Parent extents are a fallback,
        // never unioned into an already precise inner-slot line box.
        if (boxes.isEmpty) {
          for (final child in slot.children) {
            final childExtents = extents[child.id];
            if (childExtents == null) continue;
            for (final extent in childExtents.entries) {
              union(boxes, extent.key, extent.value);
            }
          }
        }
        if (boxes.isEmpty && path.isNotEmpty) {
          final parentExtents = extents[path.last.nodeId];
          if (parentExtents != null) {
            for (final extent in parentExtents.entries) {
              union(boxes, extent.key, extent.value);
            }
          }
        }
      }
      if (boxes.isEmpty) boxes[0] = rootCaretRect;
      lineBoxes[key] = boxes;
    }

    for (final position in order) {
      final key = _pathKey(position.slotPath);
      final slot = tree.slots[key] ?? MathSlot.empty;
      final positionLine = position.slotPath.isEmpty
          ? _rootLineForOffset(position.offset)
          : explicitLines[position] ??
                slotBoxes[key]?.keys.first ??
                placeholderLines[position.slotPath.isEmpty
                    ? SourceRef.root
                    : SourceRef.slot(
                        position.slotPath.last.nodeId,
                        position.slotPath.last.slotIndex,
                      )] ??
                0;
      final line = lineBoxes[key]?[positionLine] ?? _lineRect(positionLine);
      final tagged = explicitLines[position] == positionLine
          ? explicit[position]
          : null;
      final previousChild = position.offset > 0
          ? slot.children[position.offset - 1]
          : null;
      final nextChild = position.offset < slot.length
          ? slot.children[position.offset]
          : null;
      final afterStructure =
          previousChild != null &&
              _structureLines[previousChild.id] == positionLine
          ? _structureRects[previousChild.id]
          : null;
      final beforeStructure =
          nextChild != null && _structureLines[nextChild.id] == positionLine
          ? _structureRects[nextChild.id]
          : null;
      // Before a letter the caret stands at the edge where reading it starts.
      // Only the last caret of a slot stands where a letter ends.
      final rtlBefore = rtlLetters[position];
      final rtlAfter = position.offset > 0 && nextChild == null
          ? rtlLetters[MathPosition(
              slotPath: position.slotPath,
              offset: position.offset - 1,
            )]
          : null;
      late final double x;
      if (slot.isEmpty) {
        x = line.left;
      } else if (rtlBefore != null && rtlBefore.line == positionLine) {
        x = rtlBefore.before;
      } else if (rtlAfter != null && rtlAfter.line == positionLine) {
        x = rtlAfter.after;
      } else if (position.slotPath.isEmpty && position.offset == slot.length) {
        // The document end belongs to the last visual line, not the bottom of
        // the enclosing multi-line root frame.
        x = lines.isEmpty
            ? (_rootBoxRect?.right ?? line.right)
            : lines.last.rect.right;
      } else if (position.slotPath.isEmpty &&
          position.offset == 0 &&
          _rootBoxRect != null) {
        x = _rootBoxRect.left;
      } else if (afterStructure != null) {
        x = afterStructure.right;
      } else if (beforeStructure != null) {
        x = beforeStructure.left;
      } else if (tagged != null) {
        _positions[position] = Rect.fromLTWH(
          tagged.left,
          line.top,
          tagged.width,
          line.height,
        );
        _caretLines[position] = positionLine;
        continue;
      } else if (position.offset > 0) {
        x =
            extents[slot.children[position.offset - 1].id]?[positionLine]
                ?.right ??
            line.left;
      } else {
        x = extents[slot.children.first.id]?[positionLine]?.left ?? line.left;
      }
      _positions[position] = Rect.fromLTWH(x, line.top, 0, line.height);
      _caretLines[position] = positionLine;
    }

    // Every caret becomes a tap target, including the ones at structure
    // boundaries without a tagged atom.
    for (final entry in _positions.entries) {
      _caretCenters.add(
        _CaretAnchor(
          entry.key,
          entry.value.center,
          _caretLines[entry.key] ?? 0,
        ),
      );
    }
    // Atom-edge anchors keep the nearest-position fallback stable for taps in
    // the gaps between glyphs: a structure-boundary caret may share that x,
    // while the atom's own edge identifies the deeper position.
    for (final box in hitBoxes) {
      final isPlaceholder = box.ref.isRoot || box.ref.slotIndex != null;
      if (isPlaceholder) {
        _anchors.add(_CaretAnchor(box.position, box.rect.center, box.line));
      } else {
        _anchors.add(
          _CaretAnchor(
            box.position,
            Offset(box.before, box.rect.center.dy),
            box.line,
          ),
        );
        _anchors.add(
          _CaretAnchor(
            _next[box.position] ?? box.position,
            Offset(box.after, box.rect.center.dy),
            box.line,
          ),
        );
      }
    }
  }

  /// Every tagged atom/placeholder box, in paint order.
  final List<HitBox> hitBoxes;

  /// The AST the boxes were lowered from, used for `moveRight` on taps.
  final MathDocument document;

  /// Fallback caret rect for a position with no painted geometry.
  final Rect rootCaretRect;

  final Map<SourceRef, Rect> _placeholderRects;
  final Map<MathPosition, Rect> _positions = <MathPosition, Rect>{};
  final Map<MathPosition, MathPosition> _next = <MathPosition, MathPosition>{};
  final Map<MathPosition, int> _caretLines = <MathPosition, int>{};
  final Map<int, int> _rootOffsetLines = <int, int>{};

  /// Caret centres, used only for exact-centre taps.
  final List<_CaretAnchor> _caretCenters = <_CaretAnchor>[];

  /// Atom-edge anchors for the nearest-position fallback.
  final List<_CaretAnchor> _anchors = <_CaretAnchor>[];

  // Inside a glyph, allow only rounding error so a nearby parent caret
  // cannot steal a script tap. Keep structure boundaries easy to hit in gaps.
  static const double _gapCaretTapRadius = 2.0;
  static const double _caretTapRadius = 0.5;

  /// Caret order built once per layout. Both the `next` links above
  /// and selection-rect computation index into this map, avoiding an O(n²)
  /// rebuild of core's caret list for every hit box and every selection.
  final Map<MathPosition, int> _caretIndex = <MathPosition, int>{};

  /// Number of memoised selections; bounded so blink repaints stay cheap
  /// without growing for the lifetime of the document.
  @visibleForTesting
  int get cachedSelectionCount => _selectionCache.length;

  /// The rect recorded for an empty-slot or root placeholder, or `null` when
  /// [ref] does not identify one.
  Rect? placeholderRect(SourceRef ref) => _placeholderRects[ref];

  /// The rect of the caret at [position].
  ///
  /// This is a map lookup into the table built at layout time: no allocation
  /// happens on a caret blink or paint.
  Rect caretRect(MathPosition position) =>
      _positions[position] ?? rootCaretRect;

  /// The painted extent of [nodeId], or null when it has no tagged geometry.
  ///
  /// Structures use the recovered structure rect (including delimiters,
  /// radical signs and big-op glyphs); leaves use their tagged atom frame.
  /// Used by the error highlight.
  Rect? errorRect(String nodeId) =>
      _structureRects[nodeId] ??
      _frames[SourceRef.atom(nodeId)]?.rect ??
      _scriptRects[nodeId];

  /// Returns the explicit visual line containing [position].
  int lineForCaret(MathPosition position) => _caretLines[position] ?? 0;

  int _rootLineForOffset(int offset) {
    if (lines.isEmpty) return 0;
    // Explicit raw line breaks can place a later root child on another visual
    // line without a soft-wrap marker boundary. Its painted hit box supplies
    // the exact root-offset affinity in that case.
    final paintedLine = _rootOffsetLines[offset];
    if (paintedLine != null) return paintedLine;
    if (document.root.length > 0 && offset >= document.root.length) {
      return lines.length - 1;
    }
    var line = 0;
    for (var i = 0; i < rootLineStarts.length && i < lines.length; i++) {
      if (rootLineStarts[i] <= offset) line = i;
    }
    return line;
  }

  Rect _lineRect(int line) => lines.isEmpty
      ? rootCaretRect
      : lines[line < 0 ? 0 : (line >= lines.length ? lines.length - 1 : line)]
            .rect;

  /// Returns the visual line containing [localPosition], or the nearest line
  /// edge when the point lies in an inter-line gap.
  ///
  /// This is the same line rule used by [resolveTap]. Gesture code can use it to
  /// keep atom and adjacent-raw fallback hits on the tapped line. A tall line
  /// owns every point inside its painted rect; comparing centres would let a
  /// short following line steal taps near the tall line's bottom. Explicit raw
  /// lines can overlap vertically, so overlapping candidates use the topmost
  /// actual painted shape, then tagged hit-box extent, before falling back to
  /// the nearest centre.
  int lineForPoint(Offset localPosition) => _lineForPoint(localPosition);

  int _lineForPoint(Offset localPosition) {
    if (lines.isEmpty) return 0;
    final y = localPosition.dy;
    final containing = <int>[];
    var nearestEdge = 0;
    var nearestEdgeDistance = double.infinity;
    for (final line in lines) {
      final rect = line.rect;
      if (y >= rect.top && y <= rect.bottom) {
        containing.add(line.index);
        continue;
      }
      final distance = y < rect.top ? rect.top - y : y - rect.bottom;
      if (distance < nearestEdgeDistance) {
        nearestEdge = line.index;
        nearestEdgeDistance = distance;
      }
    }
    if (containing.isEmpty) return nearestEdge;
    if (containing.length == 1) return containing.single;

    final candidates = containing.toSet();
    for (final shape in _paintedShapes.reversed) {
      if (candidates.contains(shape.line) && shape.contains(localPosition)) {
        return shape.line;
      }
    }
    int? paintedLine;
    var paintedArea = double.infinity;
    for (final box in hitBoxes) {
      if (!candidates.contains(box.line) || !box.rect.contains(localPosition)) {
        continue;
      }
      final area = box.rect.width * box.rect.height;
      if (area < paintedArea) {
        paintedLine = box.line;
        paintedArea = area;
      }
    }
    if (paintedLine != null) return paintedLine;

    var nearest = containing.first;
    var nearestDistance = double.infinity;
    for (final line in lines) {
      if (!candidates.contains(line.index)) continue;
      final distance = (line.rect.center.dy - y).abs();
      if (distance < nearestDistance) {
        nearest = line.index;
        nearestDistance = distance;
      }
    }
    return nearest;
  }

  /// Returns the smallest tagged box whose rect contains [localPosition].
  ///
  /// Nested structures are painted through the atoms they contain, so rects
  /// can overlap; the tightest one wins. Returns `null` when the point lies
  /// outside every tagged box. Used by double-tap/long-press to select the
  /// exact atom or empty slot under the pointer.
  HitBox? hitTest(Offset localPosition, {int? line}) {
    HitBox? best;
    var bestArea = double.infinity;
    for (final box in hitBoxes) {
      if (line != null && box.line != line) continue;
      if (!box.rect.contains(localPosition)) continue;
      final area = box.rect.width * box.rect.height;
      if (area < bestArea) {
        best = box;
        bestArea = area;
      }
    }
    return best;
  }

  /// Resolves a local tap point to a caret position.
  ///
  /// A tap on a caret's own centre selects that caret, which gives every
  /// position — including "after a structure" — a tap target. Otherwise a tap
  /// inside an atom's rect selects the caret before it in the left half and
  /// the caret after it in the right half; a letter that reads from right to
  /// left has them the other way round. A tap in the blank area clamps to
  /// the nearest end of the formula; a tap in a gap resolves to the nearest
  /// atom edge, with ties going to the earlier caret.
  MathPosition resolveTap(Offset localPosition) {
    final line = lineForPoint(localPosition);

    // A tap on a caret's exact centre lands on that caret. This is the only
    // step that uses caret centres; other taps keep the glyph-edge behaviour.
    var centerDistance = double.infinity;
    MathPosition? centerHit;
    for (final anchor in _caretCenters) {
      if (anchor.line != line) continue;
      final distance = (anchor.point - localPosition).distance;
      if (distance < centerDistance) {
        centerDistance = distance;
        centerHit = anchor.position;
      }
    }
    final best = hitTest(localPosition, line: line);
    final radius = best == null ? _gapCaretTapRadius : _caretTapRadius;
    if (centerHit != null && centerDistance <= radius) {
      return centerHit;
    }

    MathPosition? edgeCaret({required bool last}) {
      MathPosition? result;
      for (final entry in _positions.entries) {
        if ((_caretLines[entry.key] ?? 0) != line) continue;
        result = entry.key;
        if (!last) break;
      }
      return result;
    }

    // Blank space clamps to the nearest end of the tapped visual line, never
    // to the document's first/last caret on some other line.
    if (_positions.isNotEmpty) {
      var minX = double.infinity;
      var maxX = double.negativeInfinity;
      for (final box in hitBoxes) {
        if (box.line != line) continue;
        if (box.rect.left < minX) minX = box.rect.left;
        if (box.rect.right > maxX) maxX = box.rect.right;
      }
      if (minX == double.infinity) {
        final rect = _lineRect(line);
        minX = rect.left;
        maxX = rect.right;
      }
      if (localPosition.dx > maxX) {
        return edgeCaret(last: true) ?? centerHit ?? MathPosition(offset: 0);
      }
      if (localPosition.dx < minX) {
        return edgeCaret(last: false) ?? centerHit ?? MathPosition(offset: 0);
      }
    }

    if (best != null) {
      if (best.ref.isRoot || best.ref.slotIndex != null) {
        return best.position;
      }
      final midX = best.rect.left + best.rect.width / 2;
      final inBeforeHalf = best.rtl
          ? localPosition.dx >= midX
          : localPosition.dx <= midX;
      return inBeforeHalf
          ? best.position
          : _next[best.position] ?? best.position;
    }

    var bestDistance = double.infinity;
    MathPosition? nearest;
    for (final anchor in _anchors) {
      if (anchor.line != line) continue;
      final distance = (anchor.point - localPosition).distance;
      if (distance < bestDistance) {
        bestDistance = distance;
        nearest = anchor.position;
      }
    }
    return nearest ??
        edgeCaret(last: false) ??
        centerHit ??
        MathPosition(offset: 0);
  }

  /// Resolves a vertical caret move to the nearest candidate position.
  ///
  /// Core supplies the carets stacked above/below [from]; the one whose
  /// painted caret x is closest wins, with earlier candidates breaking ties.
  /// Returns `null` at the top/bottom edge when there are no candidates.
  MathPosition? resolveVerticalMove(MathPosition from, {required bool up}) {
    if (from.slotPath.isEmpty && lines.length > 1) {
      final targetLine = lineForCaret(from) + (up ? -1 : 1);
      if (targetLine >= 0 && targetLine < lines.length) {
        final fromX = caretRect(from).left;
        MathPosition? best;
        var bestDistance = double.infinity;
        for (final position in _positions.keys) {
          if (position.slotPath.isNotEmpty ||
              lineForCaret(position) != targetLine) {
            continue;
          }
          final distance = (caretRect(position).left - fromX).abs();
          if (distance < bestDistance) {
            best = position;
            bestDistance = distance;
          }
        }
        if (best != null) return best;
      }
    }

    // Inner slots, and root carets at a visual edge, retain core's structural
    // Up/Down behavior (fraction rows, scripts, limits, and matrices).
    return resolveVerticalTarget(
      document: document,
      from: from,
      up: up,
      caretX: (position) => caretRect(position).center.dx,
    );
  }

  /// Whether [position] has a visual or structural target in [up]'s direction.
  ///
  /// Input actions use this query to enable Up/Down without duplicating the
  /// render layer's line-affinity and structural-fallback rules.
  bool canMoveVertically(MathPosition position, {required bool up}) =>
      resolveVerticalMove(position, up: up) != null;

  /// Highlight rects covering [selection].
  ///
  /// The selection is LCA-normalized and the covered sibling rects are merged
  /// into non-overlapping horizontal runs (see [selectionRectsFor]).
  ///
  /// The O(n²) computation is memoised per selection for a layout;
  /// blink repaints then reuse the same rect list.
  static const int _maxCachedSelections = 16;

  final Map<MathSelection, List<Rect>> _selectionCache =
      <MathSelection, List<Rect>>{};

  /// Cached highlight rects for [selection] in this layout.
  ///
  /// Raw endpoints are normalized once for both the cache key and geometry so
  /// equivalent effective ranges share one rect list.
  List<Rect> selectionRects(MathSelection selection) {
    final normalized = selection.normalized(document);
    final cached = _selectionCache[normalized];
    if (cached != null) return cached;
    final rects = selectionRectsFor(
      normalized,
      hitBoxes: hitBoxes,
      caretIndex: _caretIndex,
    );
    if (_selectionCache.length >= _maxCachedSelections) {
      _selectionCache.remove(_selectionCache.keys.first);
    }
    _selectionCache[normalized] = rects;
    return rects;
  }
}

List<int> _normalizeRootLineStarts(List<int> starts) {
  final result = <int>[0];
  for (final start in starts) {
    if (start < 0 || start == result.last) continue;
    result.add(start);
  }
  return List<int>.unmodifiable(result);
}
