/// Mobile selection handles and a context toolbar hosted by `MathField`.
///
/// The overlay draws one draggable handle on each end of the current
/// [MathSelection] and an [AdaptiveTextSelectionToolbar] with cut, copy, paste
/// and select-all actions. Caret positions come from the
/// attached [RenderMathEditableBox]'s hit map and are anchored to the formula
/// through a [LayerLink], so the handles track scrolling and relayout. On
/// desktop and web the same toolbar appears only when a right-click asks for
/// it, anchored at the clicked position and without handles.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        ValueListenable,
        defaultTargetPlatform,
        immutable,
        kIsWeb;
import 'package:flutter/gestures.dart'
    show DragStartBehavior, DragStartDetails, GestureDragStartCallback;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderBox, RenderObject;
import 'package:flutter/widgets.dart'
    show
        BoxDecoration,
        BoxShape,
        Clip,
        BuildContext,
        CompositedTransformFollower,
        Container,
        ContextMenuButtonItem,
        ContextMenuButtonType,
        FocusNode,
        GestureDetector,
        HitTestBehavior,
        IgnorePointer,
        Key,
        LayerLink,
        MatrixUtils,
        Offset,
        Positioned,
        Rect,
        SizedBox,
        Stack,
        State,
        StatefulWidget,
        TapRegion,
        TextSelectionToolbarAnchors,
        ValueChanged,
        ValueGetter,
        VoidCallback,
        Widget,
        WidgetsBinding;
import 'package:material_ui/material_ui.dart' show AdaptiveTextSelectionToolbar;
import 'package:math_editor_core/math_editor_core.dart'
    show MathPosition, MathSelection;

import '../controller/math_editing_controller.dart'
    show MathEditingController, PendingPasteDocument;
import '../foundation/math_clipboard.dart'
    show MathClipboard, mathClipboardHasPlainText;
import '../render/render_math_editable.dart' show RenderMathEditableBox;
import '../theme/math_editor_palette.dart' show MathEditorPalette;

/// How far a selection grip reaches beyond the selected text, for the finger.
const double mathSelectionGripReach = 30.0;

/// How far a selection grip reaches under the selected text. Narrow selections
/// share the room, so that each grip keeps its own half.
const double mathSelectionGripInset = 12.0;

/// Height of a selection grip. It starts below the formula, so a tap on the
/// selected text still reaches the formula.
const double mathSelectionGripHeight = 32.0;

/// Diameter of the dot that marks a grip.
const double mathSelectionGripDot = 12.0;

/// Key of the handle that drags the selection base.
const Key mathSelectionBaseHandleKey = Key('mathSelectionBaseHandle');

/// Key of the handle that drags the selection extent.
const Key mathSelectionExtentHandleKey = Key('mathSelectionExtentHandle');

/// Builds the selection context menu.
///
/// The default builder forwards the details to
/// `AdaptiveTextSelectionToolbar.buttonItems`.
typedef MathContextMenuBuilder = Widget Function(
  BuildContext context,
  MathContextMenuDetails details,
);

/// What a field tells its [MathContextMenuBuilder].
///
/// One object instead of separate arguments, so a later release can add a
/// detail without breaking the builders that already exist.
@immutable
final class MathContextMenuDetails {
  /// Creates the details; a detail added later is always optional here.
  const MathContextMenuDetails({
    required this.anchors,
    required this.buttonItems,
  });

  /// Where the default toolbar would point.
  final TextSelectionToolbarAnchors anchors;

  /// The actions that the default toolbar would show, in order.
  final List<ContextMenuButtonItem> buttonItems;
}

/// Draws draggable handles for [controller]'s selection plus a context
/// toolbar, anchored to the formula's transform target through [layerLink].
class MathSelectionOverlay extends StatefulWidget {
  /// Creates an overlay bound to [controller] and [layerLink].
  ///
  /// [renderBox] supplies the live render box whose hit map yields caret
  /// rects. [selectAll] backs the toolbar's select-all button; when omitted
  /// that button is still shown but does nothing.
  const MathSelectionOverlay({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.layerLink,
    required this.renderBox,
    this.clipboard,
    this.onCopy,
    this.onCut,
    this.onPaste,
    this.onSelectionChanged,
    this.selectAll,
    this.tapRegionGroupId,
    this.collapsedToolbarRequest,
    this.dismissCollapsedToolbarRequest,
    this.readOnly = false,
    this.contextMenuBuilder,
    this.contextMenuRequest,
    this.dismissContextMenuRequest,
    this.probeClipboard = !kIsWeb,
  });

  /// The editor whose selection the handles manipulate.
  final MathEditingController controller;

  /// The field's focus node; the toolbar is shown only while it has focus.
  final FocusNode focusNode;

  /// Links the handles and toolbar to the formula's transform target.
  final LayerLink layerLink;

  /// Returns the attached render box, or `null` before it is created.
  final ValueGetter<RenderMathEditableBox?> renderBox;

  /// Clipboard for copy/cut/paste; defaults to the platform clipboard.
  final MathClipboard? clipboard;

  /// Source-aware copy callback; defaults to the controller clipboard operation.
  final VoidCallback? onCopy;

  /// Source-aware cut callback; defaults to the controller clipboard operation.
  final VoidCallback? onCut;

  /// Source-aware paste callback; defaults to controller paste.
  final VoidCallback? onPaste;

  /// Selection drag callback; defaults to direct controller assignment.
  final ValueChanged<MathSelection>? onSelectionChanged;

  /// Invoked by the toolbar's "Select all" button.
  final VoidCallback? selectAll;

  /// Field tap region joined by the overlay so toolbar taps do not blur raw
  /// source editing before their callback runs.
  final Object? tapRegionGroupId;

  /// Set to `true` by a long-press on a collapsed caret (for example on an
  /// empty field). The overlay then probes the platform clipboard and, when
  /// it holds text, shows a Paste-only toolbar at the caret.
  final ValueListenable<bool>? collapsedToolbarRequest;

  /// Bumped by any field interaction (tap, drag start). Dismisses the
  /// collapsed-caret toolbar even when the interaction reproduces the
  /// current selection and therefore fires no repaint.
  final ValueListenable<int>? dismissCollapsedToolbarRequest;

  /// Whether the host field is read-only. A read-only field never offers
  /// Cut or Paste, for range selections exactly as for a collapsed caret
  /// (Copy and Select all stay available).
  final bool readOnly;

  /// Builds the context menu shown for a selection; when null the overlay
  /// uses `AdaptiveTextSelectionToolbar.buttonItems` with the same anchors
  /// and items.
  final MathContextMenuBuilder? contextMenuBuilder;

  /// Set by a right-click on a non-touch platform: the clicked global
  /// position at which to show the context menu. The overlay probes the
  /// clipboard before showing it, so a collapsed caret only offers Paste
  /// when the clipboard holds text.
  final ValueListenable<Offset?>? contextMenuRequest;

  /// Bumped by any primary interaction (tap, drag start) asking the overlay
  /// to dismiss the right-click context menu.
  final ValueListenable<int>? dismissContextMenuRequest;

  /// Whether the overlay probes the platform clipboard before showing a
  /// collapsed-caret toolbar or right-click context menu. Disabled on web so
  /// browsers do not display a native "Paste" permission popup before the user
  /// clicks Paste.
  final bool probeClipboard;

  @override
  State<MathSelectionOverlay> createState() => _MathSelectionOverlayState();
}

class _MathSelectionOverlayState extends State<MathSelectionOverlay> {
  /// The fixed end while a grip is dragged; null when none is.
  MathPosition? _anchor;
  bool _dragBase = false;

  /// The handles and toolbar that were built last, for a frame in which the
  /// formula has no settled layout to anchor new ones to.
  Widget? _shown;

  /// From the finger to the middle of the dragged caret. The grip hangs below
  /// the formula, so the finger is never on the text it selects.
  Offset _grabOffset = Offset.zero;

  /// Whether the platform clipboard held text at the last probe. Gates the
  /// collapsed-caret Paste item.
  bool _clipboardHasText = false;

  /// Whether a long-press asked for the collapsed-caret toolbar and the
  /// clipboard probe has not answered yet.
  bool _pendingCollapsedToolbar = false;

  /// Whether the collapsed-caret toolbar (Paste/Select all) is showing.
  bool _showCollapsedToolbar = false;

  /// Global position of the right-click that asked for the desktop context
  /// menu, or null when no such request is pending or showing.
  Offset? _contextMenuAnchor;

  /// Whether a right-click asked for the desktop context menu and the
  /// clipboard probe has not answered yet.
  bool _pendingContextMenu = false;

  /// Whether the right-click context menu is showing.
  bool _showContextMenu = false;

  /// Bumped whenever the selection, focus, or toolbar visibility changes
  /// so a clipboard probe started earlier cannot resurrect a stale toolbar.
  int _toolbarGeneration = 0;
  int _pasteOwnerGeneration = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.repaintNotifier.addListener(_handleSelectionChange);
    widget.focusNode.addListener(_handleFocusChange);
    widget.collapsedToolbarRequest?.addListener(_handleCollapsedToolbarRequest);
    widget.dismissCollapsedToolbarRequest?.addListener(
      _handleDismissCollapsedToolbar,
    );
    widget.contextMenuRequest?.addListener(_handleContextMenuRequest);
    widget.dismissContextMenuRequest?.addListener(_handleDismissContextMenu);
    _scheduleReposition();
  }

  @override
  void didUpdateWidget(covariant MathSelectionOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.focusNode != widget.focusNode ||
        oldWidget.clipboard != widget.clipboard ||
        oldWidget.readOnly != widget.readOnly) {
      _pasteOwnerGeneration++;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.repaintNotifier.removeListener(
        _handleSelectionChange,
      );
      widget.controller.repaintNotifier.addListener(_handleSelectionChange);
      // A probe started for the old controller must not complete against
      // the new one.
      _toolbarGeneration++;
      _anchor = null;
      _shown = null;
      _pendingCollapsedToolbar = false;
      _showCollapsedToolbar = false;
      _pendingContextMenu = false;
      _showContextMenu = false;
      _contextMenuAnchor = null;
      _clipboardHasText = false;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      oldWidget.focusNode.removeListener(_handleFocusChange);
      widget.focusNode.addListener(_handleFocusChange);
    }
    if (oldWidget.collapsedToolbarRequest != widget.collapsedToolbarRequest) {
      oldWidget.collapsedToolbarRequest?.removeListener(
        _handleCollapsedToolbarRequest,
      );
      widget.collapsedToolbarRequest?.addListener(
        _handleCollapsedToolbarRequest,
      );
    }
    if (oldWidget.dismissCollapsedToolbarRequest !=
        widget.dismissCollapsedToolbarRequest) {
      oldWidget.dismissCollapsedToolbarRequest?.removeListener(
        _handleDismissCollapsedToolbar,
      );
      widget.dismissCollapsedToolbarRequest?.addListener(
        _handleDismissCollapsedToolbar,
      );
    }
    if (oldWidget.contextMenuRequest != widget.contextMenuRequest) {
      oldWidget.contextMenuRequest?.removeListener(_handleContextMenuRequest);
      widget.contextMenuRequest?.addListener(_handleContextMenuRequest);
    }
    if (oldWidget.dismissContextMenuRequest !=
        widget.dismissContextMenuRequest) {
      oldWidget.dismissContextMenuRequest?.removeListener(
        _handleDismissContextMenu,
      );
      widget.dismissContextMenuRequest?.addListener(_handleDismissContextMenu);
    }
    _scheduleReposition();
  }

  @override
  void dispose() {
    widget.controller.repaintNotifier.removeListener(_handleSelectionChange);
    widget.focusNode.removeListener(_handleFocusChange);
    widget.collapsedToolbarRequest?.removeListener(
      _handleCollapsedToolbarRequest,
    );
    widget.dismissCollapsedToolbarRequest?.removeListener(
      _handleDismissCollapsedToolbar,
    );
    widget.contextMenuRequest?.removeListener(_handleContextMenuRequest);
    widget.dismissContextMenuRequest?.removeListener(_handleDismissContextMenu);
    super.dispose();
  }

  void _handleSelectionChange() {
    if (!mounted) return;
    // Any selection change supersedes a collapsed-toolbar request: a tap
    // dismisses it, and a long-press re-requests it afterwards (the gesture
    // reports its selection before the long-press callback fires). It also
    // dismisses the right-click context menu.
    _toolbarGeneration++;
    _pendingCollapsedToolbar = false;
    _showCollapsedToolbar = false;
    _pendingContextMenu = false;
    _showContextMenu = false;
    _contextMenuAnchor = null;
    setState(() {});
    _scheduleReposition();
  }

  void _handleFocusChange() {
    if (!mounted) return;
    if (!widget.focusNode.hasFocus) {
      _anchor = null;
      _pasteOwnerGeneration++;
      _toolbarGeneration++;
      _pendingCollapsedToolbar = false;
      _showCollapsedToolbar = false;
      _pendingContextMenu = false;
      _showContextMenu = false;
      _contextMenuAnchor = null;
    }
    setState(() {});
  }

  void _handleCollapsedToolbarRequest() {
    if (!mounted || widget.collapsedToolbarRequest?.value != true) return;
    if (!_isTouchPlatform) return;
    if (!widget.probeClipboard) {
      _pendingCollapsedToolbar = false;
      _clipboardHasText = !widget.readOnly;
      setState(() {
        _showCollapsedToolbar =
            widget.controller.selection.isCollapsed &&
            widget.focusNode.hasFocus;
      });
      return;
    }
    _pendingCollapsedToolbar = true;
    _probeClipboard();
  }

  void _handleDismissCollapsedToolbar() {
    if (!mounted) return;
    _hideCollapsedToolbar();
  }

  void _handleContextMenuRequest() {
    final anchor = widget.contextMenuRequest?.value;
    if (!mounted || anchor == null) return;
    // The right-click menu is a desktop/web affordance; touch
    // keeps its selection toolbar and handles instead.
    if (_isTouchPlatform) return;
    _contextMenuAnchor = anchor;
    if (!widget.probeClipboard) {
      _pendingContextMenu = false;
      _clipboardHasText = !widget.readOnly;
      setState(() => _showContextMenu = widget.focusNode.hasFocus);
      return;
    }
    if (widget.controller.selection.isCollapsed) {
      // Paste availability depends on the probed clipboard text, so a
      // collapsed caret waits for the probe (as the touch toolbar does).
      _pendingContextMenu = true;
    } else {
      // A range selection's items do not depend on the probe: show now and
      // let the probe merely refresh the text a later request may need.
      _pendingContextMenu = false;
      setState(() => _showContextMenu = true);
    }
    _probeClipboard();
  }

  void _handleDismissContextMenu() {
    if (!mounted) return;
    _hideContextMenu();
  }

  /// Reads the platform clipboard and shows whichever requested toolbar
  /// (collapsed-caret or right-click) is still pending. Probe results from
  /// an older generation (the user tapped, dragged, or blurred meanwhile)
  /// are dropped.
  Future<void> _probeClipboard() async {
    final generation = _toolbarGeneration;
    final clipboard = widget.clipboard ?? widget.controller.clipboard;
    bool hasText;
    try {
      hasText = await mathClipboardHasPlainText(clipboard);
    } catch (_) {
      hasText = false;
    }
    if (!mounted || generation != _toolbarGeneration) return;
    setState(() {
      _clipboardHasText = hasText;
      // A read-only field may still show the toolbar for its Select all
      // item; Paste additionally requires clipboard text (see items).
      _showCollapsedToolbar =
          _pendingCollapsedToolbar &&
          (_clipboardHasText || widget.readOnly) &&
          widget.controller.selection.isCollapsed &&
          widget.focusNode.hasFocus;
      // A probe-gated (collapsed) right-click menu shows once probed; a
      // range menu already showing is left untouched.
      if (_pendingContextMenu) {
        _showContextMenu = widget.focusNode.hasFocus;
      }
    });
  }

  void _hideCollapsedToolbar() {
    _toolbarGeneration++;
    _pendingCollapsedToolbar = false;
    if (mounted) setState(() => _showCollapsedToolbar = false);
  }

  /// Dismisses the right-click menu and drops any probe still in flight.
  void _hideContextMenu() {
    _toolbarGeneration++;
    _pendingContextMenu = false;
    if (mounted) {
      setState(() {
        _showContextMenu = false;
        _contextMenuAnchor = null;
      });
    }
  }

  /// Runs the paste callback (or the default controller paste against the
  /// freshly read platform clipboard). The default branch captures the
  /// caret at tap time so a caret move during the clipboard read cannot
  /// retarget the paste, and a failed read pastes nothing.
  Future<void> _runPaste() async {
    final onPaste = widget.onPaste;
    if (onPaste != null) {
      onPaste();
      return;
    }
    final controller = widget.controller;
    final clipboard = widget.clipboard ?? controller.clipboard;
    final at = controller.selection;
    final document = PendingPasteDocument(controller);
    final generation = _pasteOwnerGeneration;
    String? text;
    try {
      text = await clipboard.getPlainText();
    } catch (_) {
      return;
    }
    if (!mounted ||
        text == null ||
        text.isEmpty ||
        generation != _pasteOwnerGeneration ||
        !identical(widget.controller, controller) ||
        widget.readOnly ||
        !widget.focusNode.hasFocus ||
        !document.isCurrent) {
      return;
    }
    controller.pasteAt(text, at: at);
  }

  /// Whether this platform offers the mobile context toolbar.
  bool get _isTouchPlatform =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  /// Recomputes offsets after layout has rebuilt the hit map: document edits
  /// move caret rects, while a caret-only move leaves the hit map untouched.
  void _scheduleReposition() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final selection = widget.controller.selection;
    // A collapsed caret shows only the long-press Paste toolbar or
    // a requested right-click menu; without a request nothing is drawn.
    final showContextMenu = _showContextMenu && !_isTouchPlatform;
    if (selection.isCollapsed) _anchor = null;
    if (selection.isCollapsed && !_showCollapsedToolbar && !showContextMenu) {
      _shown = null;
      return const SizedBox.shrink();
    }
    final box = widget.renderBox();
    if (box == null ||
        !box.attached ||
        !box.hasSize ||
        _hasPendingLayout(box)) {
      _scheduleReposition();
      // Keep what is on screen for the one frame until the formula is laid out
      // again. Taking a grip away would end the drag that is moving it.
      return (widget.focusNode.hasFocus ? _shown : null) ??
          const SizedBox.shrink();
    }

    final selectionAnchors = _toolbarAnchors(box, selection);

    // Handles are a touch-only affordance and only while focused.
    if (!widget.focusNode.hasFocus) {
      _shown = null;
      return const SizedBox.shrink();
    }
    if (_isTouchPlatform) {
      final buttonItems = selection.isCollapsed
          ? _collapsedButtonItems()
          : _buttonItems();
      if (buttonItems.isEmpty) return const SizedBox.shrink();
      final overlay = Stack(
        clipBehavior: Clip.hardEdge,
        children: <Widget>[
          if (!selection.isCollapsed) ..._buildHandles(box, selection),
          // Like the platform's own text fields, the toolbar steps aside while
          // a grip is dragged.
          if (_anchor == null)
            _buildContextMenu(context, selectionAnchors, buttonItems),
        ],
      );
      return _shown = TapRegion(
        groupId: widget.tapRegionGroupId,
        child: overlay,
      );
    }
    // Desktop/web: the menu appears only after a right-click requested it,
    // anchored at the clicked position and without touch handles.
    if (!showContextMenu) return const SizedBox.shrink();
    final buttonItems = _contextMenuButtonItems(selection.isCollapsed);
    if (buttonItems.isEmpty) return const SizedBox.shrink();
    final anchor = _contextMenuAnchor;
    final anchors = TextSelectionToolbarAnchors(
      primaryAnchor: anchor ?? selectionAnchors.primaryAnchor,
      secondaryAnchor: anchor ?? selectionAnchors.secondaryAnchor,
    );
    final overlay = Stack(
      clipBehavior: Clip.hardEdge,
      children: <Widget>[_buildContextMenu(context, anchors, buttonItems)],
    );
    return TapRegion(groupId: widget.tapRegionGroupId, child: overlay);
  }

  /// Builds the toolbar for [anchors] and [buttonItems], honouring a custom
  /// [contextMenuBuilder] when one was supplied.
  Widget _buildContextMenu(
    BuildContext context,
    TextSelectionToolbarAnchors anchors,
    List<ContextMenuButtonItem> buttonItems,
  ) {
    final builder = widget.contextMenuBuilder;
    if (builder != null) {
      return builder(
        context,
        MathContextMenuDetails(anchors: anchors, buttonItems: buttonItems),
      );
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: anchors,
      buttonItems: buttonItems,
    );
  }

  /// Items for the right-click menu: the same set the touch toolbar offers,
  /// wrapped so pressing an action dismisses the menu.
  List<ContextMenuButtonItem> _contextMenuButtonItems(bool collapsed) {
    final items = collapsed ? _collapsedButtonItems() : _buttonItems();
    return items.map((item) {
      final onPressed = item.onPressed;
      if (onPressed == null) return item;
      return ContextMenuButtonItem(
        type: item.type,
        label: item.label,
        onPressed: () {
          _hideContextMenu();
          onPressed();
        },
      );
    }).toList();
  }

  bool _hasPendingLayout(RenderMathEditableBox box) {
    if (box.debugNeedsLayout) return true;
    var ancestor = box.parent;
    while (ancestor is RenderObject) {
      if (ancestor.debugNeedsLayout) return true;
      ancestor = ancestor.parent;
    }
    return false;
  }

  /// Where the toolbar points: the middle of the visible part of [selection],
  /// just above or just below the formula lines that it touches.
  ///
  /// The whole line counts, not only the selected part: a toolbar right above
  /// the `x` of `x + \frac{a}{b}` would cover the numerator.
  TextSelectionToolbarAnchors _toolbarAnchors(
    RenderMathEditableBox box,
    MathSelection selection,
  ) {
    final hitMap = box.hitMap;
    // A caret stands at the left edge of its rect, which is as wide as the
    // glyph after it.
    final base = hitMap.caretRect(selection.base);
    final extent = hitMap.caretRect(selection.extent);
    var bounds = Rect.fromPoints(
      base.topLeft,
      base.bottomLeft,
    ).expandToInclude(Rect.fromPoints(extent.topLeft, extent.bottomLeft));
    for (final rect in hitMap.selectionRects(selection)) {
      bounds = bounds.expandToInclude(rect);
    }
    for (final position in <MathPosition>[selection.base, selection.extent]) {
      final line = hitMap.lineForCaret(position);
      if (line >= hitMap.lines.length) continue;
      final rect = hitMap.lines[line].rect;
      bounds = Rect.fromLTRB(
        bounds.left,
        math.min(bounds.top, rect.top),
        bounds.right,
        math.max(bounds.bottom, rect.bottom),
      );
    }
    var target = MatrixUtils.transformRect(box.getTransformTo(null), bounds);
    // A long formula scrolls inside its field. Point at the part in view.
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport case final RenderBox view when view.hasSize) {
      final visible = MatrixUtils.transformRect(
        view.getTransformTo(null),
        Offset.zero & view.size,
      );
      target = Rect.fromLTRB(
        target.left.clamp(visible.left, visible.right),
        target.top.clamp(visible.top, visible.bottom),
        target.right.clamp(visible.left, visible.right),
        target.bottom.clamp(visible.top, visible.bottom),
      );
    }
    return TextSelectionToolbarAnchors(
      primaryAnchor: target.topCenter,
      secondaryAnchor:
          target.bottomCenter + const Offset(0, mathSelectionGripDot),
    );
  }

  /// The caret at [end], stretched to the height of what [selection] covers on
  /// that line: beside a fraction the caret is shorter than the fraction, and a
  /// grip right below it would lie on the denominator.
  Rect _endRect(
    RenderMathEditableBox box,
    MathSelection selection,
    MathPosition end,
  ) {
    final hitMap = box.hitMap;
    final caret = hitMap.caretRect(end);
    final index = hitMap.lineForCaret(end);
    final line = index < hitMap.lines.length ? hitMap.lines[index].rect : null;
    var top = caret.top;
    var bottom = caret.bottom;
    for (final rect in hitMap.selectionRects(selection)) {
      final middle = rect.center.dy;
      if (line != null && (middle < line.top || middle > line.bottom)) continue;
      top = math.min(top, rect.top);
      bottom = math.max(bottom, rect.bottom);
    }
    return Rect.fromLTRB(caret.left, top, caret.right, bottom);
  }

  /// Both ends of [selection]: a stem over the caret, which lets every touch
  /// through to the formula, and a grip below it.
  List<Widget> _buildHandles(
    RenderMathEditableBox box,
    MathSelection selection,
  ) {
    final baseRect = _endRect(box, selection, selection.base);
    final extentRect = _endRect(box, selection, selection.extent);
    final baseLine = box.hitMap.lineForCaret(selection.base);
    final extentLine = box.hitMap.lineForCaret(selection.extent);
    final sameLine = baseLine == extentLine;
    final baseFirst = sameLine
        ? baseRect.left <= extentRect.left
        : baseLine < extentLine;
    final inset = sameLine
        ? math.min(
            mathSelectionGripInset,
            (baseRect.left - extentRect.left).abs() / 2,
          )
        : mathSelectionGripInset;
    return <Widget>[
      _buildStem(baseRect),
      _buildStem(extentRect),
      _buildGrip(
        baseRect,
        gripKey: mathSelectionBaseHandleKey,
        first: baseFirst,
        inset: inset,
        onStart: (details) => _startDrag(details, base: true),
      ),
      _buildGrip(
        extentRect,
        gripKey: mathSelectionExtentHandleKey,
        first: !baseFirst,
        inset: inset,
        onStart: (details) => _startDrag(details, base: false),
      ),
    ];
  }

  Widget _buildStem(Rect caret) => CompositedTransformFollower(
    link: widget.layerLink,
    showWhenUnlinked: false,
    offset: caret.topLeft - const Offset(1, 0),
    child: IgnorePointer(
      child: Container(
        width: 2,
        height: caret.height,
        color: MathEditorPalette.of(context).primary,
      ),
    ),
  );

  Widget _buildGrip(
    Rect caret, {
    required Key gripKey,
    required bool first,
    required double inset,
    required GestureDragStartCallback onStart,
  }) {
    // The grip reaches away from the selection, so two grips on a narrow
    // selection stay apart.
    final left = first ? mathSelectionGripReach : inset;
    return CompositedTransformFollower(
      link: widget.layerLink,
      showWhenUnlinked: false,
      offset: caret.bottomLeft - Offset(left, 0),
      child: GestureDetector(
        key: gripKey,
        behavior: HitTestBehavior.opaque,
        // The finger's first position, before the drag was recognized, is the
        // one that the grab offset is measured from.
        dragStartBehavior: DragStartBehavior.down,
        onPanStart: onStart,
        onPanUpdate: (details) => _updateDrag(details.globalPosition),
        onPanEnd: (_) => _endDrag(),
        onPanCancel: _endDrag,
        child: SizedBox(
          width: mathSelectionGripReach + inset,
          height: mathSelectionGripHeight,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Positioned(
                left: left - mathSelectionGripDot / 2,
                top: 0,
                child: Container(
                  width: mathSelectionGripDot,
                  height: mathSelectionGripDot,
                  decoration: BoxDecoration(
                    color: MathEditorPalette.of(context).primary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _startDrag(DragStartDetails details, {required bool base}) {
    final box = widget.renderBox();
    if (box == null) return;
    final selection = widget.controller.selection;
    final dragged = base ? selection.base : selection.extent;
    setState(() {
      _dragBase = base;
      _anchor = base ? selection.extent : selection.base;
      _grabOffset =
          box.localToGlobal(box.hitMap.caretRect(dragged).centerLeft) -
          details.globalPosition;
    });
  }

  void _endDrag() {
    if (_anchor == null || !mounted) return;
    setState(() => _anchor = null);
  }

  void _updateDrag(Offset globalPosition) {
    final anchor = _anchor;
    final box = widget.renderBox();
    if (anchor == null || box == null) return;
    final position = box.hitMap.resolveTap(
      box.globalToLocal(globalPosition + _grabOffset),
    );
    final selection = _dragBase
        ? MathSelection(base: position, extent: anchor)
        : MathSelection(base: anchor, extent: position);
    // The ends may cross but never meet: a caret has no grips, so the drag
    // would end under the finger.
    if (selection.isCollapsed) return;
    final onSelectionChanged = widget.onSelectionChanged;
    if (onSelectionChanged != null) {
      onSelectionChanged(selection);
    } else {
      widget.controller.selection = selection;
    }
  }

  List<ContextMenuButtonItem> _buttonItems() {
    final controller = widget.controller;
    final clipboard = widget.clipboard ?? controller.clipboard;
    // A read-only field offers only the non-editing actions, matching the
    // collapsed-caret toolbar's Paste filter.
    return <ContextMenuButtonItem>[
      if (!widget.readOnly)
        ContextMenuButtonItem(
          type: ContextMenuButtonType.cut,
          label: 'Cut',
          onPressed:
              widget.onCut ??
              () {
                controller.cutSelection(clipboard: clipboard);
              },
        ),
      ContextMenuButtonItem(
        type: ContextMenuButtonType.copy,
        label: 'Copy',
        onPressed:
            widget.onCopy ??
            () {
              controller.copySelection(clipboard: clipboard);
            },
      ),
      if (!widget.readOnly)
        ContextMenuButtonItem(
          type: ContextMenuButtonType.paste,
          label: 'Paste',
          onPressed: () async => _runPaste(),
        ),
      ContextMenuButtonItem(
        type: ContextMenuButtonType.selectAll,
        label: 'Select all',
        onPressed: widget.selectAll,
      ),
    ];
  }

  /// Items for a collapsed caret: Paste when the platform clipboard
  /// held text at probe time, plus Select all when the document has content.
  /// Cut/Copy need a selection and are never offered here.
  List<ContextMenuButtonItem> _collapsedButtonItems() {
    final items = <ContextMenuButtonItem>[];
    if (_clipboardHasText && !widget.readOnly) {
      items.add(
        ContextMenuButtonItem(
          type: ContextMenuButtonType.paste,
          label: 'Paste',
          onPressed: () async {
            try {
              await _runPaste();
            } finally {
              _hideCollapsedToolbar();
            }
          },
        ),
      );
    }
    if (!widget.controller.document.root.isEmpty) {
      items.add(
        ContextMenuButtonItem(
          type: ContextMenuButtonType.selectAll,
          label: 'Select all',
          onPressed: widget.selectAll,
        ),
      );
    }
    return items;
  }
}
