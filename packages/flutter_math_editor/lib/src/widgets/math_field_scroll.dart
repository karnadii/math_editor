/// Scrolling, overflow affordance and caret visibility for `MathField`.
///
/// Extracted from `math_field.dart`. The single-line path keeps its
/// original horizontal scroll tree. Wrapped fields add an outer vertical
/// viewport around that same horizontal viewport, so breakable content never
/// scrolls sideways while an unbreakable atom still can. This helper coalesces
/// caret-driven requests into one post-frame update and reads the render box's
/// hit map; it never writes view state.
library;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show Scrollbar, ScrollbarTheme, Theme;

import '../controller/math_editing_controller.dart' show MathEditingController;
import '../render/render_math_editable.dart' show RenderMathEditableBox;
import '../render/soft_wrap.dart' show SoftWrapViewportScope;

/// Distance the horizontal scrollbar thumb is lowered into the decoration's
/// bottom padding. Keeping the thumb off the formula while clear of the field
/// border needs no change to `InputDecorator`'s content padding, so the hint
/// and label stay where Material places them.
const double _kScrollbarBottomOffset = 9.0;

/// Keeps the field's viewports and render box in step with the caret.
class MathFieldScroll {
  /// Creates a scroll helper over the field's live state.
  ///
  /// [externalController], when supplied, drives the horizontal
  /// viewport and stays owned by the caller; see [updateExternalController]
  /// for swapping it while the field is mounted.
  ///
  /// [useMaterialScrollbar] keeps the Material `Scrollbar` above the
  /// viewports (`MathField`, pixel-identical goldens); false selects the
  /// `widgets.dart`-only `RawScrollbar` (`EditableMath`), which
  /// needs no `ScrollbarTheme` or `Theme` ancestor.
  MathFieldScroll({
    required this.getRenderBox,
    required this.getController,
    required this.getTextDirection,
    required this.isFocused,
    required this.isMounted,
    this._externalController,
    this.useMaterialScrollbar = true,
  });

  /// Returns the attached render box, or `null` before it exists.
  final RenderMathEditableBox? Function() getRenderBox;

  /// Returns the field's current editing controller.
  final MathEditingController Function() getController;

  /// Returns the ambient text direction; RTL scrolls from the opposite edge.
  final TextDirection Function() getTextDirection;

  /// Whether the field currently has primary focus.
  final bool Function() isFocused;

  /// Whether the field's state is still mounted.
  final bool Function() isMounted;

  /// Whether to paint the Material `Scrollbar`; false uses `RawScrollbar`.
  final bool useMaterialScrollbar;

  /// The internally owned horizontal controller, used whenever no
  /// external controller is supplied. It lives for the helper's whole
  /// lifetime so swapping the external controller back to null can
  /// reuse it; it is always disposed by [dispose], even while an
  /// external controller is in use (then it was never attached).
  final ScrollController _ownedController = ScrollController();

  /// The caller-supplied horizontal controller, or null to use the
  /// internally owned one. Never disposed here.
  ScrollController? _externalController;

  /// The horizontal viewport controller shared with the scroll view:
  /// the external controller when supplied, otherwise the owned one.
  ScrollController get controller => _externalController ?? _ownedController;

  /// Replaces the caller-supplied horizontal controller, if any.
  ///
  /// The previously supplied controller is not disposed (the caller
  /// still owns it), and a null [external] restores the internally
  /// owned controller, which has been kept alive for exactly this.
  void updateExternalController(ScrollController? external) {
    _externalController = external;
  }

  /// The outer vertical viewport controller used only in wrapped mode.
  final ScrollController verticalController = ScrollController();

  /// Logical pixels of clearance kept in front of a revealed caret.
  ///
  /// The field updates this from its resolved font size on every build, so it
  /// scales with both explicit font size and the text scaler.
  double margin = 12.0;

  bool _scheduled = false;

  /// Wraps [child] in the field's scroll views.
  ///
  /// With [softWrap] false this is the original horizontal tree. Wrapped mode
  /// measures the exact horizontal viewport with [LayoutBuilder], publishes it
  /// through [SoftWrapViewportScope], and lets the outer vertical viewport grow
  /// naturally under unbounded height or scroll under bounded height.
  Widget wrap(BuildContext context, Widget child, {bool softWrap = false}) {
    if (!softWrap) return _wrapHorizontal(context, child);
    final vertical = SingleChildScrollView(
      controller: verticalController,
      scrollDirection: Axis.vertical,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewportWidth = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 0.0;
          // Width/height changes can move the caret to another visual line
          // without a controller notification. Recheck after this layout.
          scheduleEnsureCaretVisible();
          return _wrapHorizontal(
            context,
            SoftWrapViewportScope(viewportWidth: viewportWidth, child: child),
          );
        },
      ),
    );
    if (!useMaterialScrollbar) {
      return RawScrollbar(
        controller: verticalController,
        thumbVisibility: true,
        child: vertical,
      );
    }
    return Scrollbar(
      controller: verticalController,
      thumbVisibility: true,
      child: vertical,
    );
  }

  Widget _wrapHorizontal(BuildContext context, Widget child) {
    if (!useMaterialScrollbar) {
      return RawScrollbar(
        controller: controller,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: _ScrollbarMetricsAnnouncer(child: child),
        ),
      );
    }
    final theme = ScrollbarTheme.of(context);
    final offset =
        MediaQuery.maybeTextScalerOf(context)?.scale(_kScrollbarBottomOffset) ??
        _kScrollbarBottomOffset;
    return ScrollbarTheme(
      data: theme.copyWith(
        thumbColor:
            theme.thumbColor ??
            WidgetStatePropertyAll<Color>(
              Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35),
            ),
        thickness: theme.thickness ?? const WidgetStatePropertyAll<double>(3),
        // Negative margin lowers the horizontal thumb into the decoration's
        // bottom padding without changing the decorated child's layout.
        crossAxisMargin: theme.crossAxisMargin ?? -offset,
      ),
      child: Scrollbar(
        controller: controller,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: _ScrollbarMetricsAnnouncer(child: child),
        ),
      ),
    );
  }

  /// Schedules a caret-visibility pass after the current frame.
  ///
  /// Edits and arrow moves both notify the controller's repaint notifier.
  /// Reading the hit map after the frame guarantees an edit's new box tree has
  /// been laid out, so the caret rect is never stale.
  void scheduleEnsureCaretVisible() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (isMounted()) ensureCaretVisible();
    });
  }

  /// Scrolls the active viewports just enough to reveal the caret.
  ///
  /// The caret rect comes from the cached `LayoutHitMap` in render-local
  /// coordinates. Horizontal scrolling retains the existing RTL folding rule;
  /// wrapped mode additionally applies the same scaled margin vertically.
  void ensureCaretVisible() {
    final box = getRenderBox();
    if (box == null || !isFocused() || !controller.hasClients) return;
    _ensureHorizontalVisible(box);
    if (verticalController.hasClients) _ensureVerticalVisible(box);
  }

  void _ensureHorizontalVisible(RenderMathEditableBox box) {
    final scroll = controller.position;
    final viewportWidth = scroll.viewportDimension;
    if (viewportWidth <= 0) return;

    final rect = box.hitMap.caretRect(getController().selection.extent);
    final offset = scroll.pixels;
    // The viewport's scroll coordinate grows leftwards in RTL, while the box
    // tree is always laid out left-to-right. Folding the content extent turns
    // both cases into the same interval comparison.
    final contentWidth = scroll.extentTotal;
    final rtl = getTextDirection() == TextDirection.rtl;
    final caretLeft = rtl ? contentWidth - rect.right : rect.left;
    final caretRight = rtl ? contentWidth - rect.left : rect.right;
    late final double target;
    if (caretLeft < offset + margin) {
      // Caret is scrolled off the leading edge.
      target = caretLeft - margin;
    } else if (caretRight > offset + viewportWidth - margin) {
      // Caret is scrolled off the trailing edge.
      target = caretRight - viewportWidth + margin;
    } else {
      return;
    }

    // Clamping to the scroll position's extents also clamps to the content
    // width, and keeps an empty field or either end of the caret exception-free.
    final clamped = target
        .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
        .toDouble();
    if ((clamped - offset).abs() < 0.5) return;
    controller.jumpTo(clamped);
  }

  void _ensureVerticalVisible(RenderMathEditableBox box) {
    final scroll = verticalController.position;
    final viewportHeight = scroll.viewportDimension;
    if (viewportHeight <= 0) return;
    final rect = box.hitMap.caretRect(getController().selection.extent);
    final offset = scroll.pixels;
    late final double target;
    if (rect.top < offset + margin) {
      target = rect.top - margin;
    } else if (rect.bottom > offset + viewportHeight - margin) {
      target = rect.bottom - viewportHeight + margin;
    } else {
      return;
    }
    final clamped = target
        .clamp(scroll.minScrollExtent, scroll.maxScrollExtent)
        .toDouble();
    if ((clamped - offset).abs() < 0.5) return;
    verticalController.jumpTo(clamped);
  }

  /// Releases the owned viewport controllers.
  ///
  /// A caller-supplied horizontal controller is not disposed; its
  /// ownership stays with the caller.
  void dispose() {
    _ownedController.dispose();
    verticalController.dispose();
  }
}

/// Announces initial overflow metrics from inside the scrollable.
///
/// A [Scrollbar] inserted around an already-built viewport can miss the first
/// metrics notification, leaving its persistent thumb transparent. Dispatching
/// the current metrics after layout makes the affordance visible without
/// moving the formula.
class _ScrollbarMetricsAnnouncer extends StatefulWidget {
  const _ScrollbarMetricsAnnouncer({required this.child});

  final Widget child;

  @override
  State<_ScrollbarMetricsAnnouncer> createState() =>
      _ScrollbarMetricsAnnouncerState();
}

class _ScrollbarMetricsAnnouncerState
    extends State<_ScrollbarMetricsAnnouncer> {
  bool _announced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _announceOverflow();
  }

  @override
  void didUpdateWidget(covariant _ScrollbarMetricsAnnouncer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _announceOverflow();
  }

  void _announceOverflow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = Scrollable.of(context).position;
      if (position.maxScrollExtent <= 0) {
        _announced = false;
        return;
      }
      if (_announced) return;
      _announced = true;
      ScrollMetricsNotification(
        metrics: position,
        context: context,
      ).dispatch(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
