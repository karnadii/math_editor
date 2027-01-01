/// Overlay and popover coordination for `MathField`.
///
/// Extracted from `math_field.dart`. This helper owns the layer links
/// and `OverlayPortal` controllers for the selection toolbar/handles and the
/// inline-command popover. The popover is anchored to the caret through a
/// separate portal so it is never clipped by the field's scroll view or
/// decoration.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../input/command_mode_controller.dart' show CommandModeController;
import '../foundation/math_clipboard.dart' show MathClipboard;
import '../foundation/keyboard_host_port.dart' show MathKeyboardOccupancy;
import '../overlays/command_popover.dart' show CommandGhost, CommandPopover;
import '../overlays/selection_overlay.dart'
    show MathContextMenuBuilder, MathSelectionOverlay;
import '../render/render_math_editable.dart' show RenderMathEditableBox;

/// Coordinates the field's selection overlay and command popover portals.
class MathFieldOverlays {
  /// Creates an overlay coordinator over the field's live render state.
  MathFieldOverlays({
    required this.getRenderBox,
    required this.getCaret,
    required this.getFieldRect,
  });

  /// Returns the attached render box, or `null` before it exists.
  final RenderMathEditableBox? Function() getRenderBox;

  /// Returns the current caret position, used to anchor the popover.
  final MathPosition Function() getCaret;

  /// Returns the decorated field's global rect.
  ///
  /// The popover flips relative to this rect, never to the caret, so a
  /// popover placed above the field cannot cover the formula line.
  final Rect? Function() getFieldRect;

  /// Link for the selection handles and toolbar.
  final LayerLink selectionLink = LayerLink();

  /// Portal that hosts the selection handles and toolbar.
  final OverlayPortalController selectionController = OverlayPortalController();

  /// Link for the command popover.
  final LayerLink commandLink = LayerLink();

  /// Portal that hosts the command popover.
  final OverlayPortalController commandController = OverlayPortalController();

  /// Portal that hosts the ghost-completion suffix.
  final OverlayPortalController ghostController = OverlayPortalController();

  /// Set by [requestCollapsedToolbar] when a long-press lands on a collapsed
  /// caret (an empty field), asking the selection overlay to show its
  /// collapsed-caret toolbar (Paste) if the clipboard has text.
  final ValueNotifier<bool> collapsedToolbarRequest = ValueNotifier<bool>(
    false,
  );

  /// Asks the selection overlay to consider showing the collapsed-caret
  /// toolbar. Toggling through `false` first re-notifies when a previous
  /// request was never consumed by a selection change.
  void requestCollapsedToolbar() {
    if (collapsedToolbarRequest.value) {
      collapsedToolbarRequest.value = false;
    }
    collapsedToolbarRequest.value = true;
  }

  /// Counter bumped on every field interaction (tap, drag start) asking the
  /// selection overlay to dismiss the collapsed-caret toolbar. A dedicated
  /// channel is needed because a tap that reproduces the current collapsed
  /// selection does not notify the controller's repaint notifier, so the
  /// overlay's selection-change dismissal never fires.
  final ValueNotifier<int> dismissCollapsedToolbarRequest = ValueNotifier<int>(
    0,
  );

  /// Dismisses the collapsed-caret toolbar, if showing.
  void dismissCollapsedToolbar() => dismissCollapsedToolbarRequest.value++;

  /// Sends a right-click's global position to the selection overlay, asking
  /// it to show the desktop/web context menu there. Toggling through `null`
  /// first re-notifies when a repeat right-click lands on the same spot.
  final ValueNotifier<Offset?> contextMenuRequest = ValueNotifier<Offset?>(
    null,
  );

  /// Asks the selection overlay to show its right-click context menu at
  /// [globalPosition].
  void requestContextMenu(Offset globalPosition) {
    if (contextMenuRequest.value != null) contextMenuRequest.value = null;
    contextMenuRequest.value = globalPosition;
  }

  /// Counter bumped on every primary field interaction asking the selection
  /// overlay to dismiss the right-click context menu.
  final ValueNotifier<int> dismissContextMenuRequest = ValueNotifier<int>(0);

  /// Dismisses the right-click context menu, if showing.
  void dismissContextMenu() => dismissContextMenuRequest.value++;

  /// Shows all portals (called once during field initialisation).
  void show() {
    selectionController.show();
    commandController.show();
    ghostController.show();
  }

  /// Wraps [formula] with the composited transform targets both overlays need.
  Widget wrapFormula(Widget formula) => CompositedTransformTarget(
    link: selectionLink,
    child: CompositedTransformTarget(link: commandLink, child: formula),
  );

  /// Wraps [child] in the two overlay portals.
  ///
  /// Live values are passed in rather than stored so they always reflect the
  /// current controller, focus, clipboard and command-mode state.
  /// [keyboardOccupancy] carries the hosted keyboard's geometry across the
  /// `Overlay` boundary.
  Widget build({
    required Widget child,
    required MathEditingController controller,
    required FocusNode focusNode,
    required Object tapRegionGroupId,
    required MathClipboard clipboard,
    MathKeyboardOccupancy? keyboardOccupancy,
    VoidCallback? copy,
    VoidCallback? cut,
    VoidCallback? paste,
    required bool readOnly,
    ValueChanged<MathSelection>? onSelectionChanged,
    required VoidCallback selectAll,
    required CommandModeController commandMode,
    required double ghostFontSize,
    MathContextMenuBuilder? contextMenuBuilder,
    bool probeClipboard = !kIsWeb,
  }) {
    final suggestions = commandMode.suggestions;
    return OverlayPortal(
      controller: ghostController,
      overlayChildBuilder: (_) => _buildGhost(commandMode, ghostFontSize),
      child: OverlayPortal(
        controller: commandController,
        overlayChildBuilder: (_) => _buildCommandPopover(
          suggestions,
          commandMode,
          tapRegionGroupId,
          keyboardOccupancy,
        ),
        child: OverlayPortal(
          controller: selectionController,
          overlayChildBuilder: (_) => MathSelectionOverlay(
            controller: controller,
            focusNode: focusNode,
            layerLink: selectionLink,
            renderBox: getRenderBox,
            clipboard: clipboard,
            onCopy: copy,
            onCut: cut,
            onPaste: paste,
            onSelectionChanged: onSelectionChanged,
            selectAll: selectAll,
            tapRegionGroupId: tapRegionGroupId,
            collapsedToolbarRequest: collapsedToolbarRequest,
            dismissCollapsedToolbarRequest: dismissCollapsedToolbarRequest,
            readOnly: readOnly,
            contextMenuBuilder: contextMenuBuilder,
            contextMenuRequest: contextMenuRequest,
            dismissContextMenuRequest: dismissContextMenuRequest,
            probeClipboard: probeClipboard,
          ),
          child: child,
        ),
      ),
    );
  }

  /// Builds the ghost suffix anchored at the caret rect.
  ///
  /// The follower shares the popover's layer link, so the ghost tracks the
  /// formula's scroll position exactly like the popover does. Empty
  /// whenever there is no completion to show.
  Widget _buildGhost(CommandModeController commandMode, double fontSize) {
    final suffix = commandMode.ghostSuffix;
    if (suffix == null || suffix.isEmpty) return const SizedBox.shrink();
    final box = getRenderBox();
    if (box == null || !box.attached || !box.hasSize) {
      return const SizedBox.shrink();
    }
    final caret = box.hitMap.caretRect(getCaret());
    // Position in global coordinates like the popover anchor
    // (`_caretGlobal`): a follower offset computed from build-time
    // transforms goes stale under scroll. The ghost portal rebuilds on every
    // field rebuild (each command keystroke), so the global rect is
    // fresh exactly when it matters.
    final globalTopLeft = box.localToGlobal(caret.topLeft);
    return Positioned(
      left: globalTopLeft.dx + caret.width + 2,
      top: globalTopLeft.dy,
      child: CommandGhost(
        suffix: suffix,
        fontSize: fontSize,
        height: caret.height > 0 ? caret.height : fontSize,
      ),
    );
  }

  /// Builds the popover, sized to its content and flipped/clamped on screen.
  Widget _buildCommandPopover(
    List<String> suggestions,
    CommandModeController commandMode,
    Object tapRegionGroupId,
    MathKeyboardOccupancy? keyboardOccupancy,
  ) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    // Anchor the popover to the caret. Layout uses the
    // popover's *measured* size (capped at 240) for edge flipping, so a short
    // list stays below the caret instead of being flipped as if it were 240
    // tall and covering the controls underneath.
    return _PopoverLayout(
      caret: _caretGlobal,
      fieldRect: getFieldRect,
      hostedTop: keyboardOccupancy?.keyboardTop,
      geometry: keyboardOccupancy?.geometry,
      child: CommandPopover(
        query: commandMode.query ?? '',
        suggestions: suggestions,
        selectedIndex: commandMode.selectedIndex,
        onSelected: (name) => commandMode.commit(name: name),
        tapRegionGroupId: tapRegionGroupId,
      ),
    );
  }

  /// The caret rect in global coordinates.
  Offset _caretGlobal() {
    final box = getRenderBox();
    if (box == null || !box.attached || !box.hasSize) {
      return const Offset(12, 40);
    }
    final rect = box.hitMap.caretRect(getCaret());
    return box.localToGlobal(rect.bottomRight);
  }
}

/// Rebuilds the popover when a keyboard appears, moves or disappears.
///
/// The overlay child lives in a sibling subtree of the keyboard, so it reads
/// the live `FlutterView` insets and listens for metrics changes itself rather
/// than trusting an inherited `MediaQuery` that a `Scaffold` may have consumed.
class _PopoverLayout extends StatefulWidget {
  const _PopoverLayout({
    required this.caret,
    required this.fieldRect,
    required this.hostedTop,
    required this.geometry,
    required this.child,
  });

  final Offset Function() caret;
  final Rect? Function() fieldRect;
  final double? Function()? hostedTop;
  final Listenable? geometry;
  final Widget child;

  @override
  State<_PopoverLayout> createState() => _PopoverLayoutState();
}

class _PopoverLayoutState extends State<_PopoverLayout>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.geometry?.addListener(_handleGeometryChanged);
  }

  @override
  void didUpdateWidget(covariant _PopoverLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.geometry != widget.geometry) {
      oldWidget.geometry?.removeListener(_handleGeometryChanged);
      widget.geometry?.addListener(_handleGeometryChanged);
    }
  }

  @override
  void dispose() {
    widget.geometry?.removeListener(_handleGeometryChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _handleGeometryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeMetrics() {
    if (!mounted) return;
    setState(() {});
    // The field may not have been laid out at the new size yet; one more
    // frame after layout settles caret and field anchoring.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    // Live insets: the inherited MediaQuery may be stale (or consumed by a
    // Scaffold), while the view always reflects the current system keyboard.
    final view = View.of(context);
    final ratio = view.devicePixelRatio;
    final screenHeight = view.physicalSize.height / ratio;
    final systemBottom =
        math.max(view.viewInsets.bottom, view.padding.bottom) / ratio;

    // The popover is laid out in the nearest Overlay, which a nested Navigator
    // may confine to part of the window, so the field's global geometry has to
    // be translated into that overlay's own space. This is done here, during
    // build: reading the overlay from the layout delegate would touch a
    // sibling subtree while it is being laid out.
    final overlayBox = _overlayBox();
    final origin = overlayBox?.localToGlobal(Offset.zero) ?? Offset.zero;
    final overlayHeight = overlayBox?.size.height ?? screenHeight;
    // The system keyboard is anchored to the bottom of the *view*: its top in
    // overlay space follows from the overlay's global bottom.
    final systemTop = (screenHeight - systemBottom - origin.dy).clamp(
      0.0,
      overlayHeight,
    );
    Offset toLocal(Offset global) =>
        overlayBox?.globalToLocal(global) ?? global;

    final fieldRect = widget.fieldRect();
    final hostedTop = widget.hostedTop?.call();
    return CustomSingleChildLayout(
      delegate: _PopoverLayoutDelegate(
        caret: toLocal(widget.caret()),
        fieldRect: fieldRect == null
            ? null
            : Rect.fromPoints(
                toLocal(fieldRect.topLeft),
                toLocal(fieldRect.bottomRight),
              ),
        systemTop: systemTop,
        hostedTop: hostedTop == null || !hostedTop.isFinite
            ? hostedTop
            : toLocal(Offset(0, hostedTop)).dy,
      ),
      child: widget.child,
    );
  }

  /// The nearest `Overlay`'s render box, or null before it is laid out.
  RenderBox? _overlayBox() {
    final object = Overlay.of(context).context.findRenderObject();
    return object is RenderBox && object.hasSize ? object : null;
  }
}

/// Positions the command popover from its own measured size.
///
/// Values are captured when the overlay rebuilds: the caret and field rects
/// cannot be read lazily during layout (their transform chain includes render
/// objects from sibling subtrees), while the keyboard's top is exact because
/// it comes from the host's animation value, not from layout.
class _PopoverLayoutDelegate extends SingleChildLayoutDelegate {
  /// Creates a delegate anchoring the popover near [caret].
  _PopoverLayoutDelegate({
    required this.caret,
    required this.fieldRect,
    required this.systemTop,
    required this.hostedTop,
  });

  /// The caret position in the overlay's coordinate space.
  final Offset caret;

  /// The decorated field's rect, used to flip above without covering it.
  final Rect? fieldRect;

  /// Top edge of the system keyboard (or safe area) in overlay coordinates.
  final double systemTop;

  /// Top edge of the hosted math keyboard in overlay coordinates, or null
  /// when no host is visible.
  final double? hostedTop;

  static const double _gap = 4.0;
  static const double _maxWidth = 240.0;
  static const double _maxHeight = 240.0;

  /// The visible keyboard's top edge: the higher of the system inset
  /// and the hosted keyboard.
  double _keyboardTop(Size size) {
    final hosted = hostedTop;
    final top = hosted != null && hosted < systemTop ? hosted : systemTop;
    return top.clamp(0.0, size.height);
  }

  /// Room below the caret before the keyboard's top edge.
  double _spaceBelow(Size size) =>
      (_keyboardTop(size) - caret.dy - _gap).clamp(0.0, double.infinity);

  /// Room above the field, never past the keyboard's top edge.
  ///
  /// Flipping above the field must never cover the formula line.
  double _spaceAbove(Size size) {
    final anchor = fieldRect?.top ?? caret.dy;
    final limit = math.min(anchor, _keyboardTop(size));
    return (limit - _gap).clamp(0.0, double.infinity);
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final size = constraints.biggest;
    // If neither side fits the full height, shrink and let the popover
    // scroll instead of covering the keyboard or the field.
    final available = math.max(_spaceBelow(size), _spaceAbove(size));
    return BoxConstraints(
      maxWidth: _maxWidth,
      maxHeight: math.min(_maxHeight, available),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final below = _spaceBelow(size);
    final above = _spaceAbove(size);
    final aboveAnchor = math.min(
      fieldRect?.top ?? caret.dy,
      _keyboardTop(size),
    );
    final double top;
    if (childSize.height <= below) {
      top = caret.dy + _gap;
    } else if (childSize.height <= above) {
      // Anchor a flipped popover above the *field*, not the caret.
      // The caret sits inside the formula line, so flipping from it overlaps
      // the glyphs; the field's top keeps the whole formula visible.
      top = aboveAnchor - _gap - childSize.height;
    } else if (below >= above) {
      top = caret.dy + _gap;
    } else {
      top = aboveAnchor - _gap - childSize.height;
    }
    var left = caret.dx + _gap;
    if (left + childSize.width > size.width) {
      left = caret.dx - childSize.width - _gap;
    }
    final maxLeft = (size.width - childSize.width).clamp(0.0, double.infinity);
    final maxTop = (size.height - childSize.height).clamp(0.0, double.infinity);
    return Offset(left.clamp(0.0, maxLeft), top.clamp(0.0, maxTop));
  }

  @override
  bool shouldRelayout(covariant _PopoverLayoutDelegate oldDelegate) =>
      caret != oldDelegate.caret ||
      fieldRect != oldDelegate.fieldRect ||
      systemTop != oldDelegate.systemTop ||
      hostedTop != oldDelegate.hostedTop;
}
