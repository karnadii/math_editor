/// Pointer and touch gestures for the math field.
///
/// Tapping places the caret, double-tapping selects the tapped node, and
/// long-press-dragging on touch (or dragging with a mouse) selects a run with
/// raw endpoints. Ordinary touch drags are left to the surrounding scrollable.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart'
    show kDoubleTapTimeout, kTouchSlop, PanGestureRecognizer;
import 'package:flutter/widgets.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show
        MathDocument,
        MathNode,
        MathPosition,
        MathSelection,
        MathSlot,
        EditableSourceNode,
        SlotSegment;
import 'package:math_editor_core/editor_internals.dart' show moveRight;

import '../render/layout_hit_map.dart' show HitBox;
import '../render/render_math_editable.dart' show RenderMathEditableBox;

/// Supplies the live render box, or `null` before it is created.
typedef MathFieldRenderBoxGetter = RenderMathEditableBox? Function();

/// Overrides the clock used for double-tap timing.
///
/// Gesture code must not call `DateTime.now()` directly so tests can fake time.
/// Wrapping a `MathField` in this widget without changing any of its parameters
/// is enough to make double-tap detection deterministic.
class MathFieldClock extends InheritedWidget {
  /// Creates a clock override with [now] used as the time source.
  const MathFieldClock({super.key, required this.now, required super.child});

  /// Returns the current time.
  final DateTime Function() now;

  /// The clock in effect for [context], or null when there is no override.
  static MathFieldClock? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MathFieldClock>();

  @override
  bool updateShouldNotify(MathFieldClock oldWidget) => now != oldWidget.now;
}

/// Selects the top-level structure that owns the first slot in [position]'s
/// path. Used when a double-tap lands inside a nested fraction/root/script.
MathSelection _selectEnclosingStructure(
  MathDocument document,
  MathPosition position,
) {
  final ownerId = position.slotPath.first.nodeId;
  final index = document.root.children.indexWhere((n) => n.id == ownerId);
  if (index < 0) return MathSelection.collapsed(position);
  return MathSelection(
    base: MathPosition(offset: index),
    extent: MathPosition(offset: index + 1),
  );
}

/// Builds the legacy atom/structure selection at [position].
///
/// Raw double-taps are handled before this fallback. Otherwise a root-level
/// tap selects the tapped atom and a nested tap selects the whole enclosing
/// structure.
MathSelection _selectionAtPosition(
  MathDocument document,
  MathPosition position,
) {
  if (position.slotPath.isNotEmpty) {
    return _selectEnclosingStructure(document, position);
  }
  final slot = document.root;
  if (slot.isEmpty) return MathSelection.collapsed(position);
  var index = position.offset > 0 ? position.offset - 1 : 0;
  if (index >= slot.length) index = slot.length - 1;
  return MathSelection(
    base: MathPosition(offset: index),
    extent: MathPosition(offset: index + 1),
  );
}

/// Resolves the slot addressed by [path], or null for a stale position.
MathSlot? _slotAtPath(MathDocument document, List<SlotSegment> path) {
  var slot = document.root;
  for (final segment in path) {
    final childIndex = slot.children.indexWhere(
      (child) => child.id == segment.nodeId,
    );
    if (childIndex < 0) return null;
    final slots = slot.children[childIndex].slots;
    if (segment.slotIndex < 0 || segment.slotIndex >= slots.length) return null;
    slot = slots[segment.slotIndex];
  }
  return slot;
}

/// Selects a raw child at [position] in its immediate parent slot.
///
/// The caret may sit just before or just after an untagged raw node, so both
/// adjacent children are candidates. This fallback is used only when no exact
/// tagged hit box owns the point; a tagged non-raw neighbour must not select
/// the raw child before it.
MathSelection? _rawSelectionAtPosition(
  MathDocument document,
  MathPosition position, {
  Offset? localPosition,
  Iterable<HitBox> hitBoxes = const <HitBox>[],
  int? line,
  int Function(MathPosition position)? lineForCaret,
}) {
  final slot = _slotAtPath(document, position.slotPath);
  if (slot == null) return null;
  final offset = position.offset;
  final previous = offset > 0 ? slot.children[offset - 1] : null;
  final next = offset < slot.length ? slot.children[offset] : null;

  Iterable<HitBox> hitsFor(MathNode node) => hitBoxes.where(
    (hit) =>
        hit.ref.nodeId == node.id &&
        !hit.ref.isRoot &&
        (line == null || hit.line == line),
  );

  bool onTappedLine(MathNode node, int index) {
    if (line == null) return true;
    if (hitsFor(node).isNotEmpty) return true;
    // Some raw fragments have no tagged leaf. Their boundary caret still
    // carries the renderer's line affinity, which keeps the fallback local to
    // the tapped visual line.
    final caretLine = lineForCaret?.call(
      MathPosition(slotPath: position.slotPath, offset: index),
    );
    return caretLine == null || caretLine == line;
  }

  if (previous is EditableSourceNode &&
      next is EditableSourceNode &&
      localPosition != null) {
    final nextHits = hitsFor(next as MathNode);
    if (nextHits.isNotEmpty) {
      final nextStart = nextHits
          .map((hit) => hit.rect.left)
          .reduce((left, right) => left < right ? left : right);
      if (localPosition.dx < nextStart &&
          onTappedLine(previous as MathNode, offset - 1)) {
        return _selectionForChild(position.slotPath, offset - 1);
      }
    }
  }
  if (next is EditableSourceNode && onTappedLine(next as MathNode, offset)) {
    return _selectionForChild(position.slotPath, offset);
  }
  if (previous is EditableSourceNode &&
      onTappedLine(previous as MathNode, offset - 1)) {
    return _selectionForChild(position.slotPath, offset - 1);
  }
  return null;
}

MathSelection _selectionForChild(List<SlotSegment> path, int index) =>
    MathSelection(
      base: MathPosition(slotPath: path, offset: index),
      extent: MathPosition(slotPath: path, offset: index + 1),
    );

/// Builds a selection covering the node painted by [hit].
///
/// For a double-tap ([selectRaw]), a raw atom is selected in its own parent
/// slot, including when nested. A root-level tagged non-raw atom is selected
/// exactly (via `moveRight`); other nested hits resolve to their whole
/// top-level structure through the fallback.
MathSelection _selectionForHit(
  MathDocument document,
  HitBox hit, {
  required bool selectRaw,
}) {
  if (selectRaw && !hit.ref.isRoot && hit.ref.slotIndex == null) {
    final slot = _slotAtPath(document, hit.position.slotPath);
    if (slot != null) {
      final index = slot.children.indexWhere(
        (child) => child.id == hit.ref.nodeId,
      );
      if (index >= 0 && slot.children[index] is EditableSourceNode) {
        return _selectionForChild(hit.position.slotPath, index);
      }
    }
  }
  if (!hit.ref.isRoot &&
      hit.ref.slotIndex == null &&
      hit.position.slotPath.isEmpty) {
    return MathSelection(
      base: hit.position,
      extent: moveRight(document, hit.position),
    );
  }
  return _selectionAtPosition(document, hit.position);
}

/// Wraps a math formula with tap, double-tap, long-press and drag gestures.
///
/// The widget is deliberately free of controller/focus state: it reports
/// selections through [onSelectionChanged] and asks the field to take focus
/// through [onInteractionStart]. This keeps the hook in `MathField` minimal.
///
/// Double-tap is detected across tap-up callbacks rather than with a
/// `DoubleTapGestureRecognizer`: that recognizer wins the gesture arena over a
/// plain tap and would delay caret placement until the double-tap timeout.
class MathFieldGestures extends StatefulWidget {
  /// Creates a gesture detector around [child].
  const MathFieldGestures({
    super.key,
    required this.child,
    required this.getRenderBox,
    required this.onSelectionChanged,
    required this.onInteractionStart,
    this.onDoubleTap,
    this.onLongPress,
    this.onSecondaryTapUp,
  });

  /// The formula widget that receives pointer events.
  final Widget child;

  /// Returns the render box whose hit map maps points to caret positions.
  final MathFieldRenderBoxGetter getRenderBox;

  /// Called with each new caret or selection produced by a gesture.
  final ValueChanged<MathSelection> onSelectionChanged;

  /// Called when a gesture begins so the field can take focus.
  final VoidCallback onInteractionStart;

  /// Called with the selection produced by a double-tap.
  ///
  /// Runs after [onSelectionChanged] and reports both raw and ordinary node
  /// selections. Single taps, long-presses and drags do not call this hook.
  final ValueChanged<MathSelection>? onDoubleTap;

  /// Called when a long-press starts, after its node selection is reported.
  ///
  /// Lets the field surface the collapsed-caret context toolbar (Paste) on
  /// an empty field, where the long-press selection stays collapsed and no
  /// selection toolbar would otherwise appear.
  final VoidCallback? onLongPress;

  /// Called with the global position when a secondary (right) tap ends over
  /// the formula, so the field can show its desktop/web context menu there.
  ///
  /// The secondary tap never moves the caret, changes the selection, or
  /// counts towards double-tap detection: only primary taps do.
  final ValueChanged<Offset>? onSecondaryTapUp;

  @override
  State<MathFieldGestures> createState() => _MathFieldGesturesState();
}

class _MathFieldGesturesState extends State<MathFieldGestures> {
  // The platform default, not a widened local constant.
  static const _doubleTapSlop = 20.0;

  DateTime Function() _now = DateTime.now;

  DateTime? _lastTapTime;
  Offset? _lastTapPosition;
  ({DateTime time, Offset position, bool doubleTap})? _pendingTap;
  MathPosition? _dragBase;
  bool _longPressDragging = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _now = MathFieldClock.maybeOf(context)?.now ?? DateTime.now;
  }

  MathPosition _resolve(Offset globalPosition) {
    final box = widget.getRenderBox()!;
    return box.hitMap.resolveTap(box.globalToLocal(globalPosition));
  }

  HitBox? _hit(Offset globalPosition) {
    final box = widget.getRenderBox();
    if (box == null) return null;
    final localPosition = box.globalToLocal(globalPosition);
    return box.hitMap.hitTest(
      localPosition,
      line: box.hitMap.lineForPoint(localPosition),
    );
  }

  MathSelection? _selectAt(
    Offset globalPosition, {
    required bool asNode,
    bool selectRaw = false,
  }) {
    final box = widget.getRenderBox();
    if (box == null) return null;
    final position = _resolve(globalPosition);
    if (!asNode) {
      final selection = MathSelection.collapsed(position);
      widget.onSelectionChanged(selection);
      return selection;
    }
    final hit = _hit(globalPosition);
    late final MathSelection selection;
    if (hit == null) {
      final localPosition = box.globalToLocal(globalPosition);
      // A long-press on an untagged raw shell has no exact hit. Use the same
      // line-local raw fallback as double-tap; exact nested raw hits still keep
      // the existing structural-selection path below.
      final raw = _rawSelectionAtPosition(
        box.hitMap.document,
        position,
        localPosition: localPosition,
        hitBoxes: box.hitMap.hitBoxes,
        line: box.hitMap.lineForPoint(localPosition),
        lineForCaret: box.hitMap.lineForCaret,
      );
      selection = raw ?? _selectionAtPosition(box.hitMap.document, position);
    } else {
      selection = _selectionForHit(
        box.hitMap.document,
        hit,
        selectRaw: selectRaw,
      );
    }
    widget.onSelectionChanged(selection);
    return selection;
  }

  void _handleTapDown(TapDownDetails details) {
    final now = _now();
    final lastTime = _lastTapTime;
    final lastPosition = _lastTapPosition;
    _pendingTap = (
      time: now,
      position: details.globalPosition,
      doubleTap:
          lastTime != null &&
          lastPosition != null &&
          now.difference(lastTime) < kDoubleTapTimeout &&
          (lastPosition - details.globalPosition).distance < _doubleTapSlop,
    );
  }

  void _handleTapUp(TapUpDetails details) {
    final pending = _pendingTap;
    _pendingTap = null;
    if (pending == null) return;
    widget.onInteractionStart();
    _lastTapTime = pending.time;
    _lastTapPosition = pending.position;
    final selection = _selectAt(
      details.globalPosition,
      asNode: pending.doubleTap,
      selectRaw: pending.doubleTap,
    );
    if (pending.doubleTap && selection != null) {
      widget.onDoubleTap?.call(selection);
    }
  }

  void _handleSecondaryTapUp(TapUpDetails details) {
    // A right-click only asks for the context menu: it must not place the
    // caret, change the selection, or feed double-tap detection.
    widget.onSecondaryTapUp?.call(details.globalPosition);
  }

  void _handleTapCancel() {
    // A touch drag belongs to the surrounding scrollable. It must not move
    // the caret or count as the first tap of a double-tap.
    _pendingTap = null;
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    widget.onInteractionStart();
    _pendingTap = null;
    _dragBase = _resolve(details.globalPosition);
    _longPressDragging = false;
    _selectAt(details.globalPosition, asNode: true);
    widget.onLongPress?.call();
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    final base = _dragBase;
    final box = widget.getRenderBox();
    if (base == null || box == null) return;
    final extent = _resolve(details.globalPosition);
    // LongPressGestureRecognizer reports every move after accept
    // with no slop gate, so a tiny wobble during hold/release overwrote the
    // node selection with a collapsed caret. Wait until the finger moves past
    // touch slop and leaves the base caret before entering raw-range drag.
    if (!_longPressDragging) {
      if (details.offsetFromOrigin.distance < kTouchSlop || extent == base) {
        return;
      }
      _longPressDragging = true;
    }
    widget.onSelectionChanged(MathSelection(base: base, extent: extent));
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    _dragBase = null;
    _longPressDragging = false;
  }

  void _handleMouseDragStart(DragStartDetails details) {
    widget.onInteractionStart();
    _pendingTap = null;
    _dragBase = _resolve(details.globalPosition);
    widget.onSelectionChanged(MathSelection.collapsed(_dragBase!));
  }

  void _handleMouseDragUpdate(DragUpdateDetails details) {
    final base = _dragBase;
    final box = widget.getRenderBox();
    if (base == null || box == null) return;
    final extent = _resolve(details.globalPosition);
    widget.onSelectionChanged(MathSelection(base: base, extent: extent));
  }

  void _handleMouseDragEnd(DragEndDetails details) {
    _dragBase = null;
  }

  @override
  Widget build(BuildContext context) {
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: <Type, GestureRecognizerFactory>{
        PanGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
              () => PanGestureRecognizer(
                supportedDevices: const <PointerDeviceKind>{
                  PointerDeviceKind.mouse,
                },
              ),
              (instance) {
                instance
                  ..onStart = _handleMouseDragStart
                  ..onUpdate = _handleMouseDragUpdate
                  ..onEnd = _handleMouseDragEnd;
              },
            ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _handleTapDown,
        onTapUp: _handleTapUp,
        onTapCancel: _handleTapCancel,
        onSecondaryTapUp: widget.onSecondaryTapUp == null
            ? null
            : _handleSecondaryTapUp,
        onLongPressStart: _handleLongPressStart,
        onLongPressMoveUpdate: _handleLongPressMoveUpdate,
        onLongPressEnd: _handleLongPressEnd,
        child: widget.child,
      ),
    );
  }
}
